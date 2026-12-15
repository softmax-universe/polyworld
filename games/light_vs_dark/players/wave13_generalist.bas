dim spendring(63)
dim cmdid(511)
dim cmdready(511)
dim ordtag(511)
dim chopmeta(511)
dim choptree(511)
dim chopxy(511)
dim unitrole(1023)
dim prodtbl(2047)
dim ownhalls(35)
dim ownbarracks(31)
dim bases(191)
dim peonobs(63)
dim mineid(47)
dim minex(47)
dim miney(47)
dim minegold(47)
dim mineminers(47)
dim minevisit(95)
dim mineok(47)
dim minehid(63)
dim minehidx(63)
dim enlive(39)
dim enemyhalls(119)
dim poisonclouds(31)
dim catid(11)
dim catobs(11)
dim cattgt(11)
dim catfired(11)
dim catphase(11)
dim cataimxy(11)
dim catimpact(11)
dim hallwatch(59)
dim esoldxy(19)
dim allies(7)
dim lanestate(5)
dim tac(4095)
dim field(5183)
dim peers(95)
nowtick=worldtick
actmoves=0
actatks=0
actmicro=9
farmgold=0
farmwood=0
farmneed=0
pendingfood=0
soldqueued=0
archqueued=0
tailstride=1
pathn=0
pathleft=8
targetn=0
shootern=0
shotn=0
hazardn=0
tac(114)=0
if initdone=0 then
initdone=1
selfseat=selfplayer
mapdim=mapsize
unitcap=unitlimit()
starthx=homex
starthy=homey
prevgold=gold
prevwood=wood
estdelay=12
deliveryticks=3
probeissuetick=-1
probedone=0
pendbldkind=-1
pendblduntil=0
if starthx<mapdim\2 then
sidedir=1
teamoffset=0
enemyoffset=3
else
sidedir=-1
teamoffset=3
enemyoffset=0
end if
' Use the full economy and army strategy in every match.
macromode=0
if playercount=2 then
' In a duel the only enemy lane belongs to the other player.
enemyoffset=1-selfseat
focuslane=0
seatrole=0
laney=starthy
estdelay=4
else
focuslane=1
seatrole=selfseat mod 3
laney=43+46*seatrole
end if
openingmode=0
aux1=0
knightswing=0
if aux1=1 and seatrole=2 then
knightswing=1
end if
if aux1=2 and seatrole<>1 then
knightswing=1
end if
pairkey=-1
censustick=-1000
ax0=-1
ay0=-1
prev0=-1
ping0=-1000
ax1=-1
ay1=-1
prev1=-1
ping1=-1000
banksince=0
solofund=0
regroupuntil=0
splitsince=0
reliefleft=0
reliefborn=-1000
plan=0
pending=0
planuntil=0
freshrv=1
mainmineidx=-1
nataidx=-1
natbidx=-1
outaidx=-1
outbidx=-1
helplane=-1
rescueseat=-1
rescuehplow=0
solomode=0
focusenemy=enemyoffset+focuslane
focusswitchedtick=-300
laneevaltick=0
lanestate(0)=0
lanestate(1)=0
lanestate(2)=0
lanestate(3)=-1000
lanestate(4)=-1000
lanestate(5)=-1000
opphase=0
oplaunchtick=4200
opr0=0
opr1=0
opr2=0
opbarriersince=0
ophuntuntil=0
oprvx=mapdim\2-14*sidedir
oprvy=89
lastdmtick=-100
lastpingtick=-100
lasthelpdmtick=-100
lastdvtick=-200
pllastkind=-1
worstbaseidx=-1
pcminx=180
pcmaxx=-1
pcminy=180
pcmaxy=-1
defcacheepoch=1
defcachesig=-1
volleyactive=0
i=0
while i<16
spendring(i)=-100
spendring(16+i)=0
spendring(32+i)=0
spendring(48+i)=0
i=i+1
wend
i=0
while i<64
minehid(i)=0
minehidx(i)=-1
i=i+1
wend
i=0
while i<24
enemyhalls(i)=0
enemyhalls(96+i)=0
i=i+1
wend
i=0
while i<12
catid(i)=0
catobs(i)=-1
cattgt(i)=0
catfired(i)=0
catphase(i)=0
cataimxy(i)=0
catimpact(i)=0
bases(i*16)=0
i=i+1
wend
i=0
while i<60
hallwatch(i)=0
i=i+1
wend
i=0
while i<96
tac(3276+i)=0
i=i+1
wend
i=0
while i<128
tac(i)=0
i=i+1
wend
tac(124)=1
i=0
while i<8
enlive(i)=0
enlive(24+i)=0
enlive(32+i)=0
if sidedir=1 then
enlive(8+i)=mapdim-18
else
enlive(8+i)=16
end if
if i mod 3=0 then
enlive(16+i)=43
end if
if i mod 3=1 then
enlive(16+i)=89
end if
if i mod 3=2 then
enlive(16+i)=135
end if
i=i+1
wend
if enemyplayer>=0 then
if enemyplayer<8 then
enlive(8+enemyplayer)=enemyhomex
enlive(16+enemyplayer)=enemyhomey
end if
end if
stagex=starthx+14*sidedir
stagey=starthy
end if
if pendbldkind>=0 then
if nowtick>=pendblduntil then
pendbldkind=-1
end if
end if
aux1=gold
aux2=wood
prevgold=aux1
prevwood=aux2
k=nowtick mod 16
spendring(k)=nowtick
spendring(16+k)=0
spendring(32+k)=0
spendring(48+k)=0
costg=0
costw=0
costf=0
i=0
while i<16
if nowtick-spendring(i)>=estdelay then
spendring(16+i)=0
spendring(32+i)=0
spendring(48+i)=0
else
costg=costg+spendring(16+i)
costw=costw+spendring(32+i)
costf=costf+spendring(48+i)
end if
i=i+1
wend
spendgold=aux1-costg
spendwood=aux2-costw
freefood=foodcap-foodused-costf
resgold=0
reswood=0
if spendgold<0 then
spendgold=0
end if
if spendwood<0 then
spendwood=0
end if
if macromode=0 and tac(3179)=0 then
call fillk95run(2816,0,0,0)
call fillk95run(2816,1,4,2)
call fillk95run(2816,5,8,4)
call fillk95run(2816,9,10,5)
call fillk95run(2816,11,13,6)
call fillk95run(2816,14,17,7)
call fillk95run(2816,18,19,8)
call fillk95run(2816,20,22,9)
call fillk95run(2816,23,26,10)
call fillk95run(2816,27,29,11)
call fillk95run(2816,30,32,12)
call fillk95run(2816,33,35,13)
call fillk95run(2816,36,38,14)
call fillk95run(2816,39,41,15)
call fillk95run(2816,42,45,16)
call fillk95run(2816,46,48,17)
call fillk95run(2816,49,51,18)
call fillk95run(2816,52,54,19)
call fillk95run(2816,55,58,20)
call fillk95run(2816,59,61,21)
call fillk95run(2816,62,64,22)
call fillk95run(2816,65,67,23)
call fillk95run(2816,68,71,24)
call fillk95run(2816,72,74,25)
call fillk95run(2816,75,77,26)
call fillk95run(2816,78,81,27)
call fillk95run(2816,82,84,28)
call fillk95run(2816,85,87,29)
call fillk95run(2816,88,91,30)
call fillk95run(2816,92,94,31)
call fillk95run(2816,95,97,32)
call fillk95run(2816,98,101,33)
call fillk95run(2816,102,104,34)
call fillk95run(2816,105,107,35)
call fillk95run(2816,108,111,36)
call fillk95run(2816,112,114,37)
call fillk95run(2816,115,117,38)
call fillk95run(2816,118,120,39)
call fillk95run(2937,0,0,0)
call fillk95run(2937,1,5,2)
call fillk95run(2937,6,10,4)
call fillk95run(2937,11,12,5)
call fillk95run(2937,13,16,6)
call fillk95run(2937,17,21,7)
call fillk95run(2937,22,23,8)
call fillk95run(2937,24,27,9)
call fillk95run(2937,28,32,10)
call fillk95run(2937,33,35,11)
call fillk95run(2937,36,39,12)
call fillk95run(2937,40,43,13)
call fillk95run(2937,44,47,14)
call fillk95run(2937,48,50,15)
call fillk95run(2937,51,55,16)
call fillk95run(2937,56,59,17)
call fillk95run(2937,60,63,18)
call fillk95run(2937,64,66,19)
call fillk95run(2937,67,71,20)
call fillk95run(2937,72,75,21)
call fillk95run(2937,76,79,22)
call fillk95run(2937,80,83,23)
call fillk95run(2937,84,87,24)
call fillk95run(2937,88,91,25)
call fillk95run(2937,92,95,26)
call fillk95run(2937,96,99,27)
call fillk95run(2937,100,103,28)
call fillk95run(2937,104,107,29)
call fillk95run(2937,108,111,30)
call fillk95run(2937,112,115,31)
call fillk95run(2937,116,119,32)
call fillk95run(2937,120,120,33)
call fillk95run(3058,0,0,0)
call fillk95run(3058,1,6,2)
call fillk95run(3058,7,12,4)
call fillk95run(3058,13,14,5)
call fillk95run(3058,15,19,6)
call fillk95run(3058,20,25,7)
call fillk95run(3058,26,27,8)
call fillk95run(3058,28,32,9)
call fillk95run(3058,33,38,10)
call fillk95run(3058,39,42,11)
call fillk95run(3058,43,46,12)
call fillk95run(3058,47,51,13)
call fillk95run(3058,52,56,14)
call fillk95run(3058,57,59,15)
call fillk95run(3058,60,65,16)
call fillk95run(3058,66,70,17)
call fillk95run(3058,71,74,18)
call fillk95run(3058,75,78,19)
call fillk95run(3058,79,84,20)
call fillk95run(3058,85,89,21)
call fillk95run(3058,90,93,22)
call fillk95run(3058,94,98,23)
call fillk95run(3058,99,103,24)
call fillk95run(3058,104,107,25)
call fillk95run(3058,108,112,26)
call fillk95run(3058,113,117,27)
call fillk95run(3058,118,120,28)
tac(3179)=1
end if
drank=0
di=nowtick mod 12
dj=nowtick mod 48
dk=obscount
if macromode=0 and(magecnt>0 or catcnt>0)and dk<=360 and(di=1 or di=5 or di=9)then
drank=1
end if
volleyactive=0
if macromode=0 and nowtick>30 and dk<=340 and(di=8 or dj=12 or dj=23 or dj=36 or dj=47 or sweepmode=0 and(di=6 or di=10))then
volleyactive=1
end if
hallcnt=0
halldonecnt=0
raxcnt=0
raxdonecnt=0
twrcnt=0
unarmedtwr=0
farmcnt=0
farmdonecnt=0
incoming540=0
incoming576=0
farmp540=0
farmp576=0
millid=0
milldone=0
millalmost=0
millx=starthx
milly=starthy
smithid=0
smithdone=0
smithalmost=0
churchid=0
churchdone=0
churchalmost=0
church2id=0
church2done=0
church2almost=0
churchcnt=0
if nowtick mod 2=0 then
nearown=0
nearfoes=0
end if
enmageseen=0
wsid=0
wsx=0
wsy=0
wshp=999999
pendsummonslots=0
stablesid=0
stablesdone=0
stablesalmost=0
busysites=0
foodcoming=0
stallidx=-1
repairbld=0
repairx=0
repairy=0
repairurgent=0
hallcrisis=0
repairercnt=0
obsunpaidgold=0
obsunpaidwood=0
obsqueuedfood=0
pendingfood=0
soldqueued=0
archqueued=0
tac(3455)=0
tac(3460)=0
tac(3461)=0
tac(3466)=0
tac(3467)=0
tac(3468)=0
tac(111)=0
tac(115)=0
if macromode=0 and nowtick mod 48=35 then
tac(116)=0
tac(117)=0
tac(118)=0
end if
if macromode=0 then
i=0
while i<12
tac(3276+i*8+7)=0
i=i+1
wend
end if
resqueuedmask=0
macropaidpeons=0
macropaidbldg=0
macropaidbldw=0
macrocarrywood=0
planfarmcnt=0
planraxcnt=0
planmill=0
plansmith=0
planchurch=0
planstables=0
plantwrcnt=0
planhallcnt=0
peonlistcnt=0
allyenstr0=0
allyenstr1=0
allydefstr0=0
allydefstr1=0
allyenxy0=0
allyenxy1=0
allyhplow0=0
allyhplow1=0
peoncnt=0
peonqueued=0
peonmini=999999
peonmaxi=-1
idlepeoncnt=0
minercnt=0
lumbercnt=0
soldcnt=0
archcnt=0
knightcnt=0
knightqueued=0
catcnt=0
catqueued=0
clericcnt=0
clericqueued=0
magecnt=0
magequeued=0
skelcnt=0
armycnt=0
homeguardcnt=0
homeguardstr=0
homedefstr=0
defneedstr=0
defgold=0
defwood=0
deffood=0
raidercnt=0
earlyraidcnt=0
armysumx=0
armysumy=0
armyfrontn=0
prevleadx=leadx
prevleady=leady
leadx=0
leady=0
leadbest=999999
formsumx=0
formsumy=0
formn=0
assaultcnt=0
rvreadycnt=0
allyrvcnt=0
lp0=0
lp1=0
lp2=0
clcnt=0
mgcnt=0
pccnt=0
pcminx=180
pcmaxx=-1
pcminy=180
pcmaxy=-1
if macromode=0 then
aux1=poisoncloudcount()
if aux1>16 then
aux1=16
end if
i=0
while i<aux1
if poisoncloudticksleft(i)>12 then
tx=poisoncloudx(i)
ty=poisoncloudy(i)
k=poisoncloudradius(i)
poisonclouds(pccnt)=tx*256+ty
poisonclouds(16+pccnt)=k
if tx-k<pcminx then
pcminx=tx-k
end if
if tx+k>pcmaxx then
pcmaxx=tx+k
end if
if ty-k<pcminy then
pcminy=ty-k
end if
if ty+k>pcmaxy then
pcmaxy=ty+k
end if
pccnt=pccnt+1
end if
i=i+1
wend
end if
knightlistcnt=0
catlistcnt=0
leadcatx=0
leadcaty=0
leadcatbest=999999
ecatcnt=0
earchcnt=0
eclcnt=0
eraidcnt=0
esoldcnt=0
corpcnt=0
i=0
while i<12
catobs(i)=-1
i=i+1
wend
homeencnt=0
homeenstr=0
homeenid=0
homeenx=0
homeeny=0
proxyid=0
proxyx=0
proxyy=0
entwrid=0
entwrx=0
entwry=0
entwrcnt=0
enarchcnt=0
visenbldid=0
visenbldx=0
visenbldy=0
visenhallid=0
visenhallx=0
visenhally=0
allyfrontcnt=0
allysumx=0
allysumy=0
tac(4073)=0
tac(4074)=0
tac(4075)=0
tac(4076)=100
i=0
while i<8
enlive(i)=0
i=i+1
wend
enlivecnt=0
allycnt=0
i=0
cnt=neighborcount
while i<cnt
id=neighbor(i)
if id>=0 then
if id<8 then
k=relation(id)
if k=2 then
enlive(id)=1
enlivecnt=enlivecnt+1
end if
if k=3 then
if allycnt<4 then
allies(allycnt)=id
ty=89
if id mod 3=0 then
ty=43
end if
if id mod 3=2 then
ty=135
end if
allies(4+allycnt)=starthx*256+ty
allycnt=allycnt+1
end if
end if
end if
end if
i=i+1
wend
if macromode=0 then
tx=-1
ty=-1
if allycnt>=1 then
tx=allies(0)
end if
if allycnt>=2 then
ty=allies(1)
end if
k=8*(tx+1)+(ty+1)
if k<>pairkey then
pairkey=k
mix0=0
ax0=-1
ay0=-1
prev0=-1
role0=0
ping0=-1000
mix1=0
ax1=-1
ay1=-1
prev1=-1
role1=0
ping1=-1000
censustick=-1000
if tx mod 3<>0 and ty mod 3<>0 then
if seatrole<>0 then
h2a0=0
opr0=0
end if
end if
if tx mod 3<>1 and ty mod 3<>1 then
if seatrole<>1 then
h2a1=0
opr1=0
end if
end if
if tx mod 3<>2 and ty mod 3<>2 then
if seatrole<>2 then
h2a2=0
opr2=0
end if
end if
end if
end if
i=0
while i<minecnt
mineminers(i)=0
i=i+1
wend
aux1=ownbuildings
aux2=aux1+ownunits
aux3=obscount
i=0
while i<basecnt
bases(i*16+3)=-1
i=i+1
wend
i=0
while i<aux1
osub=obssub(i)
id=obsid(i)
ux=obsx(i)
uy=obsy(i)
if drank<>0 then
dkey=4*(uy\5*36+ux\5)
if dkey>=0 and dkey<5184 then
if field(dkey)<>nowtick+1 then
field(dkey)=nowtick+1
field(dkey+1)=1
else
field(dkey+1)=field(dkey+1)+1
end if
end if
end if
k=obsunderconstruction(i)
if k<>0 then
if pendbldkind=osub then
pendbldkind=-1
end if
end if
if k<>0 then
busysites=busysites+1
if osub=1 then
if macromode<>0 then
foodcoming=foodcoming+4
else
tx=obsneedsbuilder(i)
if tx=0 then
foodcoming=foodcoming+4
incoming540=incoming540+4
incoming576=incoming576+4
end if
tac(3461)=tac(3461)+1
daux=uy*180+ux
dj=0
drow=-1
while dj<12 and drow<0
dk=3276+dj*8
if tac(dk+4)=id or tac(dk+6)>0 and tac(dk+1)=daux then
drow=dk
end if
dj=dj+1
wend
if drow>=0 then
tac(drow+4)=id
if tx<>0 then
tac(drow+6)=4
else
tac(drow+6)=3
end if
tac(drow+7)=1
end if
end if
end if
if osub=0 then
if macromode<>0 then
foodcoming=foodcoming+10
else
if obsneedsbuilder(i)=0 then
tx=obshp(i)
ty=obsmaxhp(i)
if ty>0 then
daux=1200*(ty-tx)\ty
if daux<=540 then
foodcoming=foodcoming+10
incoming540=incoming540+10
end if
if daux<=576 then
incoming576=incoming576+10
end if
end if
end if
end if
end if
if stallidx<0 then
if obsneedsbuilder(i)<>0 then
stallidx=i
end if
end if
if macromode=0 and homeenstr>0 and nowtick mod 4=0 then
tx=obshp(i)
ty=obsmaxhp(i)
dj=0
drow=-1
dk=-1
while dj<12 and drow<0
dkey=3674+dj*8
if tac(dkey)=id then
drow=dkey
else
if(tac(dkey)=0 or nowtick-tac(dkey+5)>120)and dk<0 then
dk=dkey
end if
end if
dj=dj+1
wend
if drow<0 and dk>=0 then
drow=dk
tac(drow)=id
tac(drow+1)=osub
tac(drow+2)=uy*180+ux
tac(drow+3)=nowtick
tac(drow+5)=nowtick
tac(drow+6)=tx
tac(drow+7)=0
end if
if drow>=0 then
daux=nowtick-tac(drow+5)
if daux>=12 then
dval=tac(drow+6)-tx
if dval>0 and ty>0 and nowtick>=tac(drow+7)then
costg=dval*24\daux
costw=buildticks(osub)*(ty-tx)\ty
if costw<24 then
costw=24
end if
zzrparg0=tx
zzrparg1=costg
zzrparg2=deliveryticks
zzrparg3=costw
zzrptmp0=zzrparg1<=0
if zzrptmp0=0 then
zzrptmp0=zzrparg0<=0
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg3<=0
end if
if zzrptmp0 then
dok=0
else
dok=zzrparg0*24>zzrparg1*zzrparg2
if dok then
dok=zzrparg0*24<=zzrparg1*zzrparg3
end if
end if
if dok then
res=cancel(id)
tac(drow+7)=nowtick+estdelay+16
end if
end if
tac(drow+5)=nowtick
tac(drow+6)=tx
end if
end if
end if
else
if osub=0 or osub=4 then
tx=obshp(i)
ty=obsmaxhp(i)
if macromode=0 and osub=0 then
dj=0
drow=-1
dk=-1
while dj<12 and drow<0
dkey=dj*5
if hallwatch(dkey)=id then
drow=dkey
else
if hallwatch(dkey)=0 and dk<0 then
dk=dkey
end if
end if
dj=dj+1
wend
if drow<0 and dk>=0 then
drow=dk
hallwatch(drow)=id
hallwatch(drow+1)=nowtick
hallwatch(drow+2)=tx
hallwatch(drow+3)=0
hallwatch(drow+4)=0
end if
if drow>=0 then
if nowtick-hallwatch(drow+1)>=24 then
daux=hallwatch(drow+2)-tx
if daux<0 then
daux=0
end if
if tx<ty then
daux=daux+repairercnt*8
end if
hallwatch(drow+3)=daux
hallwatch(drow+2)=tx
hallwatch(drow+1)=nowtick
end if
end if
end if
if tx<ty then
if osub=0 then
if tx*100<ty*60 then
repairurgent=1
end if
if tx*100<ty*45 then
hallcrisis=1
end if
if repairbld=0 or tac(3468)=0 or tx*100<ty*85 then
repairbld=id
repairx=ux
repairy=uy
tac(3468)=1
tac(3467)=ty-tx
tac(3466)=16
if drow>=0 then
tac(3466)=hallwatch(drow+3)
end if
end if
else
if osub=4 then
if repairbld=0 then
repairbld=id
repairx=ux
repairy=uy
tac(3468)=0
tac(3467)=ty-tx
tac(3466)=0
end if
end if
end if
end if
end if
end if
if osub=0 then
if hallcnt<12 then
ownhalls(hallcnt)=id
ownhalls(12+hallcnt)=ux*256+uy
if k=0 then
ownhalls(24+hallcnt)=2
halldonecnt=halldonecnt+1
else
if obshp(i)*100>=obsmaxhp(i)*88 then
ownhalls(24+hallcnt)=1
else
ownhalls(24+hallcnt)=0
end if
end if
call scantrainqueue(id)
if probedone=0 then
if probeissuetick>=0 then
if trainingcount(id)>0 then
tx=nowtick-probeissuetick
deliveryticks=tx
if deliveryticks<3 then
deliveryticks=3
end if
if deliveryticks>12 then
deliveryticks=12
end if
if tx<4 then
tx=4
end if
if tx>14 then
tx=14
end if
estdelay=tx
probedone=1
end if
end if
end if
j=0
flag=0
bestidx=-1
while j<basecnt and flag=0
if bases(j*16)=id then
bestidx=j
flag=1
end if
j=j+1
wend
if flag=0 then
if basecnt<12 then
bestidx=basecnt
basecnt=basecnt+1
end if
end if
if bestidx>=0 then
key=bestidx*16
if flag=0 then
bases(key)=id
bases(key+9)=0
bases(key+10)=0
bases(key+15)=0
end if
bases(key+1)=ux*256+uy
tx=20
if distance(ux,uy,starthx,starthy)<=12 then
tx=32
else
if nataidx>=0 then
if distance(ux,uy,nathx,nathy)<=14 then
tx=22
end if
end if
end if
bases(key+2)=tx
if k<>0 then
bases(key+3)=100
else
tx=obsmaxhp(i)
if tx>0 then
bases(key+3)=obshp(i)*100\tx
else
bases(key+3)=100
end if
end if
bases(key+4)=0
bases(key+5)=0
bases(key+6)=0
bases(key+7)=0
bases(key+8)=0
bases(key+11)=0
bases(key+12)=0
bases(key+13)=0
bases(key+14)=0
end if
hallcnt=hallcnt+1
end if
end if
if osub=1 then
farmcnt=farmcnt+1
if k=0 then
farmdonecnt=farmdonecnt+1
end if
end if
if osub=2 then
if raxcnt<16 then
ownbarracks(raxcnt)=id
if k=0 then
ownbarracks(16+raxcnt)=2
raxdonecnt=raxdonecnt+1
else
if obshp(i)*100>=obsmaxhp(i)*88 then
ownbarracks(16+raxcnt)=1
else
ownbarracks(16+raxcnt)=0
end if
end if
call scantrainqueue(id)
raxcnt=raxcnt+1
end if
end if
if osub=3 then
if millid=0 or k=0 then
millid=id
millx=ux+1
milly=uy+1
if k=0 then
milldone=1
millalmost=1
else
if obshp(i)*100>=obsmaxhp(i)*88 then
millalmost=1
end if
end if
end if
call scanresearchqueue(id)
end if
if osub=4 then
tx=towerupgradetarget(id)
if unarmedtwr=0 then
if towerupgrade(id)=0 then
if tx=0 then
if k=0 or obshp(i)*100>=obsmaxhp(i)*85 then
unarmedtwr=id
end if
end if
end if
end if
if towerupgradedeferred(id)<>0 then
if tx<>0 then
obsunpaidgold=obsunpaidgold+towerupgradegold(tx)
obsunpaidwood=obsunpaidwood+towerupgradewood(tx)
end if
end if
twrcnt=twrcnt+1
end if
if osub=5 then
if stablesid=0 or k=0 then
stablesid=id
if k=0 then
stablesdone=1
stablesalmost=1
else
if obshp(i)*100>=obsmaxhp(i)*88 then
stablesalmost=1
end if
end if
end if
call scanresearchqueue(id)
end if
if osub=6 then
churchcnt=churchcnt+1
if churchid=0 then
churchid=id
if k=0 then
churchdone=1
churchalmost=1
else
if obshp(i)*100>=obsmaxhp(i)*88 then
churchalmost=1
end if
end if
else
if church2id=0 then
church2id=id
if k=0 then
church2done=1
church2almost=1
else
if obshp(i)*100>=obsmaxhp(i)*88 then
church2almost=1
end if
end if
else
if k=0 and churchdone=0 then
churchid=id
churchdone=1
churchalmost=1
end if
end if
end if
call scantrainqueue(id)
call scanresearchqueue(id)
end if
if osub=7 then
if smithid=0 or k=0 then
smithid=id
if k=0 then
smithdone=1
smithalmost=1
else
if obshp(i)*100>=obsmaxhp(i)*88 then
smithalmost=1
end if
end if
end if
call scanresearchqueue(id)
end if
i=i+1
wend
i=0
while i<basecnt
key=i*16
if bases(key+3)<0 then
basecnt=basecnt-1
if i<basecnt then
tx=basecnt*16
j=0
while j<16
bases(key+j)=bases(tx+j)
j=j+1
wend
end if
bases(basecnt*16)=0
else
i=i+1
end if
wend
dval=basecnt
i=0
while i<basecnt
dval=(dval*31+bases(i*16+1)*17+bases(i*16+2))mod 1000000007
i=i+1
wend
if dval<>defcachesig then
defcachesig=dval
defcacheepoch=defcacheepoch+1
if defcacheepoch>4095 then
defcacheepoch=1
i=532
while i<1024
tac(i)=0
i=i+1
wend
end if
end if
i=aux1
while i<aux2
osub=obssub(i)
id=obsid(i)
ux=obsx(i)
uy=obsy(i)
if drank<>0 then
dkey=4*(uy\5*36+ux\5)
if dkey>=0 and dkey<5184 then
if field(dkey)<>nowtick+1 then
field(dkey)=nowtick+1
field(dkey+1)=1
else
field(dkey+1)=field(dkey+1)+1
end if
end if
end if
key=id mod 512
if cmdid(key)<>id then
cmdid(key)=id
cmdready(key)=0
ordtag(key)=0
chopmeta(key)=0
choptree(key)=-1
chopxy(key)=0
unitrole(key)=0
unitrole(512+key)=0
end if
if osub=0 then
if peonlistcnt<64 then
peonobs(peonlistcnt)=i
peonlistcnt=peonlistcnt+1
end if
peoncnt=peoncnt+1
if i<peonmini then
peonmini=i
end if
if i>peonmaxi then
peonmaxi=i
end if
if obsidle(i)<>0 then
idlepeoncnt=idlepeoncnt+1
end if
k=obsmineassignment(i)
costw=obsstate(i)
if costw=15 or costw=16 then
repairercnt=repairercnt+1
end if
if k<>0 then
minercnt=minercnt+1
tx=k mod 64
if minehid(tx)=k then
j=minehidx(tx)
if j>=0 then
if j<minecnt then
mineminers(j)=mineminers(j)+1
end if
end if
else
j=0
flag=0
while j<minecnt and flag=0
if mineid(j)=k then
mineminers(j)=mineminers(j)+1
minehid(tx)=k
minehidx(tx)=j
flag=1
end if
j=j+1
wend
end if
else
if macromode<>0 then
if costw<>12 then
if costw<>13 then
if obsidle(i)=0 then
lumbercnt=lumbercnt+1
macrocarrywood=macrocarrywood+obsresource(i)
end if
end if
end if
else
if costw<>12 and costw<>13 and costw<>14 and costw<>15 and costw<>16 and costw<>17 then
if obsidle(i)=0 then
lumbercnt=lumbercnt+1
end if
end if
end if
end if
if costw=12 then
tx=plannedbuildkind(id)
if tx>=0 then
busysites=busysites+1
if tx=0 then
planhallcnt=planhallcnt+1
if macromode<>0 then
foodcoming=foodcoming+10
end if
end if
if tx=1 then
planfarmcnt=planfarmcnt+1
foodcoming=foodcoming+4
if macromode=0 then
tac(3461)=tac(3461)+1
dj=0
drow=-1
while dj<12 and drow<0
dk=3276+dj*8
if tac(dk+6)>0 and tac(dk)=id then
drow=dk
end if
dj=dj+1
wend
if drow>=0 then
tac(drow+6)=2
tac(drow+7)=1
end if
end if
end if
if tx=2 then
planraxcnt=planraxcnt+1
end if
if tx=3 then
planmill=1
end if
if tx=4 then
plantwrcnt=plantwrcnt+1
end if
if tx=5 then
planstables=1
end if
if tx=6 then
planchurch=1
end if
if tx=7 then
plansmith=1
end if
macropaidbldg=macropaidbldg+buildcostgold(tx)
macropaidbldw=macropaidbldw+buildcostwood(tx)
if pendbldkind=tx then
pendbldkind=-1
end if
end if
end if
else
armycnt=armycnt+1
k=unitrole(key)
if(osub=1 or osub=2)and k=0 and id<>scoutid then
if osub=1 then
soldcnt=soldcnt+1
else
archcnt=archcnt+1
if volleyactive<>0 and shootern<64 then
tac(3610+shootern)=i
shootern=shootern+1
end if
end if
if obshp(i)*100>=obsmaxhp(i)*35 then
assaultcnt=assaultcnt+1
tac(115)=tac(115)+1
if sidedir=1 and ux<=mapdim\2+24 or sidedir=-1 and ux>=mapdim\2-24 then
dk=532+key mod 492
dval=defcacheepoch*524288+(180*ux+uy)*16
daux=tac(dk)-dval
if daux>=0 and daux<=12 then
bestidx=daux-1
else
best=999
bestidx=-1
j=0
while j<basecnt
ty=bases(j*16+1)
dist=distance(ux,uy,ty\256,ty mod 256)
if dist<=bases(j*16+2)then
if dist<best then
best=dist
bestidx=j
end if
end if
j=j+1
wend
tac(dk)=dval+bestidx+1
end if
if bestidx>=0 then
bases(bestidx*16+6)=bases(bestidx*16+6)+2
end if
end if
if opphase=1 or opphase=2 then
if distance(ux,uy,oprvx,oprvy)<=14 then
rvreadycnt=rvreadycnt+1
end if
end if
if macromode=0 and nowtick mod 2=0 then
tx=formx
ty=formy
if tx<=0 then
tx=stagex
ty=stagey
end if
if ux-tx>=-14 and ux-tx<=14 and uy-ty>=-14 and uy-ty<=14 then
nearown=nearown+1
end if
end if
end if
if armycnt<28 or(i+nowtick)mod 2=0 then
if armycnt<12 or distance(ux,uy,starthx,starthy)>14 then
armysumx=armysumx+ux
armysumy=armysumy+uy
armyfrontn=armyfrontn+1
if prevleadx>0 then
if distance(ux,uy,prevleadx,prevleady)<=18 then
formsumx=formsumx+ux
formsumy=formsumy+uy
formn=formn+1
end if
end if
if atkx>0 then
dist=distance(ux,uy,atkx,atky)
if dist<leadbest then
leadbest=dist
leadx=ux
leady=uy
end if
end if
end if
end if
else
if osub=1 then
soldcnt=soldcnt+1
end if
if osub=2 then
archcnt=archcnt+1
if volleyactive<>0 and shootern<64 and k<>2 and k<>5 and k<>7 then
tac(3610+shootern)=i
shootern=shootern+1
end if
end if
if osub=3 then
magecnt=magecnt+1
if mgcnt<8 then
tac(164+mgcnt)=id
tac(172+mgcnt)=ux*256+uy
tac(180+mgcnt)=mana(id)
mgcnt=mgcnt+1
end if
end if
if osub=4 then
knightcnt=knightcnt+1
if knightlistcnt<12 then
tac(316+knightlistcnt)=i
knightlistcnt=knightlistcnt+1
end if
end if
if osub=5 then
catcnt=catcnt+1
if atkx>0 then
dist=distance(ux,uy,atkx,atky)
if dist<leadcatbest then
leadcatbest=dist
leadcatx=ux
leadcaty=uy
end if
end if
j=0
flag=0
bestidx=-1
while j<12 and flag=0
if catid(j)=id then
catobs(j)=i
flag=1
else
if catid(j)=0 then
if bestidx<0 then
bestidx=j
end if
end if
end if
j=j+1
wend
if flag=0 then
if bestidx>=0 then
catid(bestidx)=id
catobs(bestidx)=i
cattgt(bestidx)=0
catfired(bestidx)=0
catphase(bestidx)=0
cataimxy(bestidx)=0
catimpact(bestidx)=0
end if
end if
end if
if osub=6 then
clericcnt=clericcnt+1
if clcnt<12 then
tac(128+clcnt)=id
tac(140+clcnt)=ux*256+uy
tac(152+clcnt)=mana(id)
clcnt=clcnt+1
end if
end if
if osub=8 then
skelcnt=skelcnt+1
end if
if osub=7 or osub=9 then
tx=obshp(i)
ty=obsmaxhp(i)
if tx<ty and tx<wshp then
wsid=id
wsx=ux
wsy=uy
wshp=tx
end if
end if
tx=2
if osub=4 then
tx=3
end if
if osub=5 then
tx=4
end if
if osub=6 or osub=8 then
tx=1
end if
if k=1 then
homeguardcnt=homeguardcnt+1
homeguardstr=homeguardstr+tx
bestid=unitrole(512+key)
if bestid<>0 then
j=0
flag=0
while j<basecnt and flag=0
if bases(j*16)=bestid then
bases(j*16+7)=bases(j*16+7)+tx
flag=1
end if
j=j+1
wend
if flag=0 then
unitrole(key)=0
unitrole(512+key)=0
k=0
end if
end if
end if
if k=3 then
raidercnt=raidercnt+1
end if
if k=5 then
earlyraidcnt=earlyraidcnt+1
end if
if k=7 then
if tac(101)=0 or unitrole(512+key)<>tac(100)then
unitrole(key)=0
unitrole(512+key)=0
k=0
else
tac(111)=tac(111)+1
end if
end if
costg=1
if osub<>6 then
if osub<>3 then
if obshp(i)*100<obsmaxhp(i)*35 then
costg=0
end if
end if
end if
if osub<>6 then
if osub<>3 then
if costg<>0 then
if sidedir=1 and ux<=mapdim\2+24 or sidedir=-1 and ux>=mapdim\2-24 then
dk=532+key mod 492
dval=defcacheepoch*524288+(180*ux+uy)*16
daux=tac(dk)-dval
if daux>=0 and daux<=12 then
bestidx=daux-1
else
best=999
bestidx=-1
j=0
while j<basecnt
ty=bases(j*16+1)
dist=distance(ux,uy,ty\256,ty mod 256)
if dist<=bases(j*16+2)then
if dist<best then
best=dist
bestidx=j
end if
end if
j=j+1
wend
tac(dk)=dval+bestidx+1
end if
if bestidx>=0 then
bases(bestidx*16+6)=bases(bestidx*16+6)+tx
end if
end if
end if
end if
end if
if osub<>6 then
if osub<>3 then
if osub<>5 then
if id<>scoutid then
if k<>3 then
if k<>5 then
if k<>1 then
if k<>2 then
if k<>6 then
if k<>7 then
if costg<>0 then
assaultcnt=assaultcnt+1
if osub=1 or osub=2 then
tac(115)=tac(115)+1
end if
if opphase=1 or opphase=2 then
if distance(ux,uy,oprvx,oprvy)<=14 then
rvreadycnt=rvreadycnt+1
end if
end if
if macromode=0 and nowtick mod 2=0 then
tx=formx
ty=formy
if tx<=0 then
tx=stagex
ty=stagey
end if
if ux-tx>=-14 and ux-tx<=14 and uy-ty>=-14 and uy-ty<=14 then
nearown=nearown+1
end if
end if
end if
if armycnt<28 or(i+nowtick)mod 2=0 then
if armycnt<12 or distance(ux,uy,starthx,starthy)>14 then
armysumx=armysumx+ux
armysumy=armysumy+uy
armyfrontn=armyfrontn+1
if prevleadx>0 then
if distance(ux,uy,prevleadx,prevleady)<=18 then
formsumx=formsumx+ux
formsumy=formsumy+uy
formn=formn+1
end if
end if
if atkx>0 then
dist=distance(ux,uy,atkx,atky)
if dist<leadbest then
leadbest=dist
leadx=ux
leady=uy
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
end if
end if
end if
i=i+1
wend
if macromode=0 then
spendgold=spendgold-obsunpaidgold
if spendgold<0 then
spendgold=0
end if
spendwood=spendwood-obsunpaidwood
if spendwood<0 then
spendwood=0
end if
freefood=foodcap-foodused-obsqueuedfood-pendingfood
i=0
while i<16
dk=3866+i*6
daux=tac(dk+1)
if daux>0 then
if nowtick>=tac(dk+2)then
tac(dk)=0
tac(dk+1)=0
tac(dk+2)=0
tac(dk+3)=0
else
pendsummonslots=pendsummonslots+daux
end if
end if
i=i+1
wend
committedbodies=ownunits+obsqueuedfood+pendingfood+pendsummonslots
i=0
while i<12
dk=3276+i*8
daux=tac(dk+6)
if daux>0 then
if tac(dk+7)=0 then
if daux=1 and nowtick<=tac(dk+2)+estdelay+4 then
tac(3460)=tac(3460)+1
tac(3461)=tac(3461)+1
else
tac(dk)=0
tac(dk+1)=0
tac(dk+4)=0
tac(dk+6)=0
daux=0
end if
else
if daux=2 and nowtick-tac(dk+2)>180 then
tac(dk+6)=0
daux=0
end if
end if
if daux=1 or daux=2 then
farmp540=farmp540+1
farmp576=farmp576+1
end if
end if
i=i+1
wend
end if
if macromode<>0 then
tx=peoncnt+macropaidpeons-5
if tx<0 then
tx=0
end if
ty=0
if millid<>0 then
ty=1
end if
aux1=hallcnt-1
if aux1<0 then
aux1=0
end if
estgoldgath=gold+tx*unitcostgold(0)+aux1*buildcostgold(0)+farmcnt*buildcostgold(1)+ty*buildcostgold(3)+raxcnt*buildcostgold(2)-1000
estwoodgath=wood+aux1*buildcostwood(0)+farmcnt*buildcostwood(1)+ty*buildcostwood(3)+raxcnt*buildcostwood(2)-400
if estgoldgath<0 then
estgoldgath=0
end if
if estwoodgath<0 then
estwoodgath=0
end if
end if
j=0
while j<12
if catid(j)<>0 then
if catobs(j)<0 then
catid(j)=0
cattgt(j)=0
catfired(j)=0
catphase(j)=0
cataimxy(j)=0
catimpact(j)=0
else
catlistcnt=catlistcnt+1
end if
end if
j=j+1
wend
if macromode=0 and nowtick>=2016 and nowtick mod 48=11 and aux3<=420 then
if censustick=nowtick-48 and mix0 mod 512>=4 and ax0>=0 then
prev0=ax0*256+ay0
else
prev0=-1
end if
if censustick=nowtick-48 and mix1 mod 512>=4 and ax1>=0 then
prev1=ax1*256+ay1
else
prev1=-1
end if
mix0=0
ax0=0
ay0=0
mix1=0
ax1=0
ay1=0
end if
zzrparg0=aux3
if zzrparg0>700 then
tailstride=4
else
if zzrparg0>560 then
tailstride=3
else
if zzrparg0>420 then
tailstride=2
else
tailstride=1
end if
end if
end if
if(ownunits>105 and aux3>260 or aux3>300)and tailstride<2 then
tailstride=2
end if
if aux3>380 and tailstride<3 then
tailstride=3
end if
if aux3>460 and tailstride<4 then
tailstride=4
end if
if aux3>560 and tailstride<5 then
tailstride=5
end if
if tailstride<1 then
tailstride=1
end if
if macromode=0 and nowtick>=2016 and nowtick mod 48=11 then
tac(4063)=tac(4063)+1
tac(4065)=0
if tailstride=1 then
tac(4065)=1
end if
j=0
while j<2
drow=j*48
peers(drow+42)=peers(drow+33)
peers(drow+43)=peers(drow+27)
peers(drow+27)=0
peers(drow+28)=0
peers(drow+29)=0
peers(drow+30)=0
peers(drow+31)=0
peers(drow+32)=0
peers(drow+33)=0
peers(drow+34)=0
j=j+1
wend
end if
tac(4064)=(nowtick+tac(4063))mod tailstride
i=aux2+tac(4064)
while i<aux3
kind=obskind(i)
if kind=3 then
if nowtick<=30 or nowtick mod 8>=1 and nowtick mod 8<=tailstride then
id=obsid(i)
ux=obsx(i)
uy=obsy(i)
k=obsresource(i)
call recordmine(id,ux,uy,k)
if nowtick<=24 then
if k>=40000 then
if sidedir=1 and ux>mapdim\2 or sidedir=-1 and ux<mapdim\2 then
tx=1
if uy<66 then
tx=0
end if
if uy>112 then
tx=2
end if
j=enemyoffset+tx
if sidedir=1 then
enlive(8+j)=ux+8
else
enlive(8+j)=ux-9
end if
enlive(16+j)=uy
end if
end if
end if
end if
end if
if kind=1 or kind=2 then
owner=obsowner(i)
if owner>=0 then
if owner<8 then
if owner<>selfseat then
k=0
if enlive(owner)<>0 then
k=2
else
if owner>=teamoffset and owner<teamoffset+3 then
k=3
end if
end if
if k=3 and drank<>0 and tailstride=1 then
di=obsx(i)
dj=obsy(i)
dkey=4*(dj\5*36+di\5)
if dkey>=0 and dkey<5184 then
if field(dkey)<>nowtick+1 then
field(dkey)=nowtick+1
field(dkey+1)=1
else
field(dkey+1)=field(dkey+1)+1
end if
end if
end if
if k=3 then
if kind=1 and nowtick mod 4<2 or opphase<=2 or clericcnt<4 and clcnt<8 and nowtick mod 4<2 or macromode=0 and nowtick>=2016 and nowtick mod 48=11 and aux3<=420 or(seatrole=1 or nowtick>=2000 and nowtick<15000)and(aux3<=560 or nowtick mod 6<3)and nowtick mod 4<2 then
osub=obssub(i)
if kind=2 and osub<>0 and clericcnt>0 and nowtick mod 2=0 then
tx=obshp(i)
ty=obsmaxhp(i)
if tx>0 and ty>0 and tx<ty then
dval=tx*100\ty
if dval<tac(4076)then
if dval<88 then
ux=obsx(i)
uy=obsy(i)
flag=0
if formx>0 then
if distance(ux,uy,formx,formy)<=18 then
flag=1
end if
end if
if flag=0 and rescueseat>=0 then
if distance(ux,uy,rescuex,rescuey)<=16 then
flag=1
end if
end if
if flag=0 and tac(4078)=3 then
if distance(ux,uy,tac(4082),tac(4083))<=16 then
flag=1
end if
end if
if flag<>0 then
tac(4073)=obsid(i)
tac(4074)=ux
tac(4075)=uy
tac(4076)=dval
end if
end if
end if
end if
end if
if macromode=0 and nowtick>=2016 and nowtick mod 48=11 and allycnt>0 then
drow=-1
if owner=allies(0)then
drow=0
end if
if allycnt>=2 and owner=allies(1)then
drow=48
end if
if drow>=0 then
if kind=1 then
if osub=0 then
if obsunderconstruction(i)=0 then
peers(drow+33)=peers(drow+33)+1
peers(drow+2)=obsx(i)*256+obsy(i)
end if
end if
if osub=3 then
peers(drow+34)=peers(drow+34)or 1
end if
if osub=7 then
peers(drow+34)=peers(drow+34)or 2
end if
if osub=6 then
peers(drow+34)=peers(drow+34)or 4
end if
if osub=4 then
peers(drow+34)=peers(drow+34)or 8
end if
end if
if kind=2 then
if osub=0 then
peers(drow+32)=peers(drow+32)+1
end if
if osub=1 or osub=2 or osub=4 or osub=5 then
peers(drow+27)=peers(drow+27)+1
end if
if osub=1 or osub=4 then
if obshp(i)*2>=obsmaxhp(i)then
peers(drow+28)=peers(drow+28)+1
end if
end if
if osub=2 then
peers(drow+29)=peers(drow+29)+1
end if
if osub=5 or osub=6 then
if osub=6 then
peers(drow+30)=peers(drow+30)+1
else
peers(drow+31)=peers(drow+31)+1
end if
peers(drow+40)=nowtick
dk=(nowtick\48+i)mod 4
tac(4066+dk)=obsid(i)
end if
end if
end if
end if
if macromode=0 and nowtick>=2016 and nowtick mod 48=11 and aux3<=420 and allycnt>0 then
bestidx=-1
if owner=allies(0)then
bestidx=0
else
if allycnt>=2 and owner=allies(1)then
bestidx=1
end if
end if
if bestidx>=0 then
tx=mix0
if bestidx=1 then
tx=mix1
end if
if kind=1 and osub=0 then
if obsunderconstruction(i)=0 then
if tx\1048576<2 then
tx=tx+1048576
end if
end if
end if
if kind=2 then
if osub=0 then
if tx\512 mod 512<511 then
tx=tx+512
end if
end if
if osub=1 or osub=2 or osub=4 then
if tx mod 512<511 then
tx=tx+1
ux=obsx(i)
uy=obsy(i)
if bestidx=0 then
ax0=ax0+ux
ay0=ay0+uy
else
ax1=ax1+ux
ay1=ay1+uy
end if
end if
end if
if osub=6 then
tx=tx or 262144
end if
if osub=5 then
tx=tx or 524288
end if
end if
if bestidx=0 then
mix0=tx
else
mix1=tx
end if
end if
end if
if kind=1 then
if osub=0 then
ux=obsx(i)
uy=obsy(i)
j=0
while j<allycnt
if allies(j)=owner then
ty=allies(4+j)mod 256
if distance(ux,uy,starthx,ty)<24 then
allies(4+j)=ux*256+uy
end if
if nowtick<15000 then
if nowtick>=2000 then
if obsunderconstruction(i)=0 then
if obshp(i)*100<obsmaxhp(i)*88 then
if j=0 then
allyhplow0=1
end if
if j=1 then
allyhplow1=1
end if
end if
end if
end if
end if
end if
j=j+1
wend
end if
end if
if nowtick<15000 then
if kind=2 then
if osub<>0 then
if nowtick>=2000 then
if nowtick mod 4<2 then
if allycnt>0 then
ux=obsx(i)
uy=obsy(i)
if sidedir=1 and ux<=mapdim\2+12 or sidedir=-1 and ux>=mapdim\2-12 then
tx=allies(4)
ty=2*tailstride
if distance(ux,uy,tx\256,tx mod 256)<=26 then
allydefstr0=allydefstr0+ty
end if
if allycnt>=2 then
tx=allies(5)
if distance(ux,uy,tx\256,tx mod 256)<=26 then
allydefstr1=allydefstr1+ty
end if
end if
end if
end if
end if
end if
end if
end if
end if
if kind=2 then
if osub<>0 then
if osub<>6 then
if osub<>5 then
if osub<>3 then
if opphase=1 or opphase=2 then
ux=obsx(i)
uy=obsy(i)
if distance(ux,uy,oprvx,oprvy)<=16 then
allyrvcnt=allyrvcnt+1
end if
end if
if seatrole=1 then
if nowtick mod 4<2 then
ux=obsx(i)
uy=obsy(i)
flag=0
if atkx>0 then
if distance(ux,uy,atkx,atky)<=64 then
flag=1
end if
end if
if flag=0 then
if distance(ux,uy,starthx,starthy)>22 then
if uy-starthy>=-26 and uy-starthy<=26 then
flag=1
end if
end if
end if
if flag<>0 then
allysumx=allysumx+ux
allysumy=allysumy+uy
allyfrontcnt=allyfrontcnt+1
if prevleadx>0 then
if distance(ux,uy,prevleadx,prevleady)<=18 then
formsumx=formsumx+ux
formsumy=formsumy+uy
formn=formn+1
end if
end if
if atkx>0 then
dist=distance(ux,uy,atkx,atky)
if dist<leadbest then
leadbest=dist
leadx=ux
leady=uy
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
if kind=2 then
if osub=6 then
if clcnt<12 then
tac(128+clcnt)=obsid(i)
tac(140+clcnt)=obsx(i)*256+obsy(i)
tac(152+clcnt)=80
clcnt=clcnt+1
end if
end if
end if
end if
end if
if k=2 then
id=obsid(i)
osub=obssub(i)
ux=obsx(i)
uy=obsy(i)
if kind=1 then
if sidedir=1 and ux<=mapdim\2+24 or sidedir=-1 and ux>=mapdim\2-24 then
best=999
bestidx=-1
j=0
while j<basecnt
ty=bases(j*16+1)
dist=distance(ux,uy,ty\256,ty mod 256)
if dist<=34 then
if dist<best then
best=dist
bestidx=j
end if
end if
j=j+1
wend
if bestidx>=0 then
if bases(bestidx*16+13)=0 then
bases(bestidx*16+13)=id
bases(bestidx*16+14)=ux*256+uy
end if
end if
end if
if osub=0 then
call recordenemyhall(id,owner,ux,uy)
enlive(8+owner)=ux
enlive(16+owner)=uy
enlive(24+owner)=0
enlive(32+owner)=nowtick
if visenhallid=0 or owner=focusenemy or owner=enemyoffset+seatrole then
visenhallid=id
visenhallx=ux
visenhally=uy
end if
else
if osub<>1 and nowtick mod 4<2 then
if distance(ux,uy,enlive(8+owner),enlive(16+owner))<=16 then
enlive(32+owner)=nowtick
end if
end if
end if
if osub=4 then
entwrcnt=entwrcnt+1
if entwrid=0 or owner=focusenemy then
entwrid=id
entwrx=ux
entwry=uy
end if
if sidedir=1 and ux>=mapdim\2-16 or sidedir=-1 and ux<=mapdim\2+16 then
if uy<68 then
lp0=lp0+10
else
if uy>112 then
lp2=lp2+10
else
lp1=lp1+10
end if
end if
end if
end if
if macromode=0 and(osub=4 or osub=0)then
dj=0
drow=-1
dk=0
daux=2000000000
while dj<8 and drow<0
if tac(dj*8)=id then
drow=dj
else
if tac(dj*8+7)<daux then
daux=tac(dj*8+7)
dk=dj
end if
end if
dj=dj+1
wend
if drow<0 then
drow=dk
end if
dkey=drow*8
tac(dkey+0)=id
tac(dkey+1)=owner
tac(dkey+2)=osub
tac(dkey+3)=uy*180+ux
if osub=0 then
tac(dkey+4)=4
tac(dkey+5)=3
else
tac(dkey+4)=2
tac(dkey+5)=2
end if
tac(dkey+6)=obshp(i)
tac(dkey+7)=nowtick
end if
if visenbldid=0 or owner=focusenemy or owner=enemyoffset+seatrole then
visenbldid=id
visenbldx=ux
visenbldy=uy
end if
end if
if kind=2 then
if macromode=0 and nowtick mod 48=35 then
flag=0
if distance(ux,uy,starthx,starthy)<=18 then
flag=1
end if
if flag=0 and nathx>0 then
if distance(ux,uy,nathx,nathy)<=18 then
flag=1
end if
end if
if flag=0 and formx>0 then
if distance(ux,uy,formx,formy)<=18 then
flag=1
end if
end if
if flag=0 then
daux=uy-laney
if daux<0 then
daux=0-daux
end if
if daux<=18 then
flag=1
end if
end if
if flag<>0 then
if osub=2 then
tac(116)=tac(116)+1
end if
if osub=1 or osub=4 then
tac(117)=tac(117)+1
end if
if osub=5 then
tac(118)=tac(118)+1
end if
end if
end if
if volleyactive<>0 and shootern>=2 then
dval=0
if formx>0 and ux-formx>=-15 and ux-formx<=15 and uy-formy>=-15 and uy-formy<=15 then
dval=1
end if
if dval=0 and homeenstr>0 and ux-homeenx>=-15 and ux-homeenx<=15 and uy-homeeny>=-15 and uy-homeeny<=15 then
dval=1
end if
if dval=0 and ux-starthx>=-18 and ux-starthx<=18 and uy-starthy>=-18 and uy-starthy<=18 then
dval=1
end if
if dval<>0 then
daux=90
if osub=0 then
daux=60
end if
if osub=2 then
daux=150
end if
if osub=3 then
daux=360
end if
if osub=4 then
daux=120
end if
if osub=5 then
daux=320
end if
if osub=6 then
daux=280
end if
if osub=7 then
daux=220
end if
if osub=8 or osub=9 then
daux=55
end if
drow=-1
if daux>=90 or targetn<4 then
if targetn<12 then
drow=targetn
targetn=targetn+1
else
if daux>=140 then
dj=0
while dj<12 and drow<0
if tac(2560+dj*8+6)<120 then
drow=dj
end if
dj=dj+1
wend
end if
end if
end if
if drow>=0 then
dkey=2560+drow*8
tac(dkey)=id
tac(dkey+1)=ux
tac(dkey+2)=uy
tac(dkey+3)=obshp(i)
tac(dkey+4)=osub
tac(dkey+5)=owner
tac(dkey+6)=daux
tac(dkey+7)=0
end if
end if
end if
if osub<>0 then
if macromode=0 and nowtick mod 2=0 then
tx=formx
ty=formy
if tx<=0 then
tx=stagex
ty=stagey
end if
if ux-tx>=-18 and ux-tx<=18 and uy-ty>=-18 and uy-ty<=18 then
nearfoes=nearfoes+tailstride
end if
end if
if osub=3 then
enmageseen=1
end if
if sidedir=1 and ux<=mapdim\2 or sidedir=-1 and ux>=mapdim\2 then
encrosseduntil=nowtick+360
end if
if sidedir=1 and ux>=mapdim\2-16 or sidedir=-1 and ux<=mapdim\2+16 then
tx=2
if osub=4 then
tx=3
end if
if osub=5 then
tx=6
end if
if osub=6 then
tx=3
end if
if osub=3 then
tx=4
end if
if uy<68 then
lp0=lp0+tx
else
if uy>112 then
lp2=lp2+tx
else
lp1=lp1+tx
end if
end if
end if
end if
if osub=2 then
enarchcnt=enarchcnt+1
if earchcnt<12 then
tac(212+earchcnt)=id
tac(224+earchcnt)=ux*256+uy
earchcnt=earchcnt+1
else
if(i+nowtick)mod 4=0 then
if formx>0 then
if distance(ux,uy,formx,formy)<=16 then
tx=id mod 12
tac(212+tx)=id
tac(224+tx)=ux*256+uy
end if
end if
end if
end if
end if
if osub=5 then
if ecatcnt<12 then
tac(188+ecatcnt)=id
tac(200+ecatcnt)=ux*256+uy
ecatcnt=ecatcnt+1
end if
end if
if osub=6 or osub=3 then
tx=obshp(i)
if osub=3 then
tx=tx+1024
end if
if eclcnt<12 then
tac(236+eclcnt)=id
tac(248+eclcnt)=ux*256+uy
tac(260+eclcnt)=tx
eclcnt=eclcnt+1
else
flag=0
if osub=3 and nowtick mod 4<2 then
flag=1
else
if nowtick mod 8<2 and formx>0 then
if distance(ux,uy,formx,formy)<=22 then
flag=1
end if
end if
end if
if flag<>0 then
j=0
best=-1
bestidx=-1
while j<12
ty=distance(tac(248+j)\256,tac(248+j)mod 256,formx,formy)
if tac(260+j)>=1024 then
ty=ty-200
end if
if ty>best then
best=ty
bestidx=j
end if
j=j+1
wend
if bestidx>=0 then
if osub=3 or distance(ux,uy,formx,formy)<best then
tac(236+bestidx)=id
tac(248+bestidx)=ux*256+uy
tac(260+bestidx)=tx
end if
end if
end if
end if
end if
if osub=0 then
if eraidcnt<16 then
tac(284+eraidcnt)=id
tac(300+eraidcnt)=ux*256+uy
eraidcnt=eraidcnt+1
end if
end if
if osub=1 then
if esoldcnt<20 then
esoldxy(esoldcnt)=ux*256+uy
esoldcnt=esoldcnt+1
else
if nowtick mod 4<2 then
if formx>0 then
if distance(ux,uy,formx,formy)<=14 then
esoldxy(id mod 20)=ux*256+uy
end if
end if
end if
end if
end if
if sidedir=1 and ux<=mapdim\2+24 or sidedir=-1 and ux>=mapdim\2-24 then
best=999
bestidx=-1
j=0
while j<basecnt
ty=bases(j*16+1)
dist=distance(ux,uy,ty\256,ty mod 256)
if dist<=bases(j*16+2)then
if dist<best then
best=dist
bestidx=j
end if
end if
j=j+1
wend
if bestidx>=0 then
key=bestidx*16
bases(key+5)=bases(key+5)+1
tx=2
if osub=0 or osub=6 then
tx=1
end if
if osub=3 then
tx=4
end if
if osub=4 then
tx=3
end if
if osub=5 then
tx=6
end if
tx=tx*tailstride
bases(key+4)=bases(key+4)+tx
if bases(key+11)=0 then
bases(key+11)=id
bases(key+12)=ux*256+uy
end if
if nowtick<5000 then
if rushseentick=0 then
rushseentick=nowtick
end if
end if
end if
if nowtick<15000 then
if nowtick>=2000 then
if allycnt>0 then
if osub<>0 then
tx=2
if osub=3 then
tx=4
end if
if osub=4 then
tx=3
end if
if osub=5 then
tx=6
end if
tx=tx*tailstride
ty=allies(4)
if distance(ux,uy,ty\256,ty mod 256)<=28 then
allyenstr0=allyenstr0+tx
if allyenxy0=0 then
allyenxy0=ux*256+uy
end if
end if
if allycnt>=2 then
ty=allies(5)
if distance(ux,uy,ty\256,ty mod 256)<=28 then
allyenstr1=allyenstr1+tx
if allyenxy1=0 then
allyenxy1=ux*256+uy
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
end if
if nowtick mod 12=3 then
if kind>3 then
if clericcnt>=2 then
if corpcnt<12 then
if obsraisable(i)<>0 then
tac(328+corpcnt)=obsx(i)*256+obsy(i)
corpcnt=corpcnt+1
end if
end if
end if
end if
end if
i=i+tailstride
wend
if macromode=0 then
if nearfoes>=2 or targetn>0 then
lastcombattick=nowtick
end if
if nowtick>=14400 then
bestid=visenhallid
if bestid=0 then
bestid=entwrid
end if
if bestid<>0 then
k=obsindexof(bestid)
if k>=0 then
aux1=obshp(k)
if bestid<>objid then
objid=bestid
objhplow=aux1
objstallsince=nowtick
objstalled=0
else
if aux1<objhplow then
objhplow=aux1
objstallsince=nowtick
objstalled=0
else
objstalled=nowtick-objstallsince
end if
end if
else
objid=0
objstalled=0
end if
else
objid=0
objstalled=0
end if
end if
end if
if drank<>0 and tailstride=1 then
gridtick=nowtick+1
end if
if macromode=0 and nowtick mod 48=35 then
di=tac(116)
dk=tac(118)
if dk>=1 then
if tac(121)<nowtick+576 then
tac(121)=nowtick+576
end if
if tac(120)<nowtick+576 then
tac(120)=nowtick+576
end if
end if
if di>=5 or di>=3 and enarchseen>0 then
if tac(119)>0 and nowtick-tac(119)<=96 then
if tac(120)<nowtick+576 then
tac(120)=nowtick+576
end if
end if
tac(119)=nowtick
end if
end if
if macromode=0 and nowtick>=2016 and nowtick mod 48=11 and aux3<=420 then
j=0
while j<allycnt and j<2
tx=mix0
ux=ax0
uy=ay0
costg=prev0
costw=role0
if j=1 then
tx=mix1
ux=ax1
uy=ay1
costg=prev1
costw=role1
end if
k=tx mod 512
cnt=tx\512 mod 512
costf=tx\1048576
if k>0 then
ux=ux\k
uy=uy\k
else
ux=-1
uy=-1
end if
if j=0 then
ax0=ux
ay0=uy
else
ax1=ux
ay1=uy
end if
aux1=0
if ux>=0 then
aux1=(ux-starthx)*sidedir
end if
flag=0
if ux>=0 then
if(ux-mapdim\2)*sidedir>=-8 then
flag=1
end if
if costg>=0 then
ty=costg\256
dist=distance(ty,costg mod 256,ux,uy)
if dist<=10 and(ux-ty)*sidedir>=1 then
flag=1
end if
end if
end if
bestidx=0
if k>=6 and aux1>=28 and flag<>0 then
bestidx=1
else
if(costf>=2 or cnt>=12)and aux1<28 then
bestidx=2
else
if nowtick>=4320 and costf<=1 and cnt<=4 and k<=2 then
bestidx=3
end if
end if
end if
aux2=costw mod 8
best=costw\8
if censustick=nowtick-48 and bestidx=best then
aux2=bestidx
end if
costw=aux2+8*bestidx
if j=0 then
role0=costw
else
role1=costw
end if
j=j+1
wend
censustick=nowtick
end if
if macromode=0 and nowtick>=2016 and nowtick mod 48=11 then
i=0
while i<4
id=tac(4066+i)
if id>0 then
k=obsindexof(id)
if k>=0 then
owner=obsowner(k)
drow=-1
if allycnt>=1 and owner=allies(0)then
drow=0
end if
if allycnt>=2 and owner=allies(1)then
drow=48
end if
if drow>=0 then
peers(drow+40)=nowtick
end if
else
tac(4066+i)=0
end if
end if
i=i+1
wend
j=0
while j<allycnt and j<2
drow=j*48
if tac(4065)<>0 then
peers(drow+39)=peers(drow+39)+1
else
peers(drow+39)=0
end if
ux=ax0
uy=ay0
if j=1 then
ux=ax1
uy=ay1
end if
if ux>0 then
tx=peers(drow+37)
if tx>0 then
peers(drow+38)=(ux-tx)*sidedir
end if
if nowtick mod 96=11 then
peers(drow+37)=ux
end if
peers(drow+35)=ux
peers(drow+36)=uy
if peers(drow+27)>=6 and peers(drow+38)<=1 and(entwrcnt>0 or enarchcnt>=5)then
if peers(drow+41)=0 then
peers(drow+41)=nowtick
end if
else
peers(drow+41)=0
end if
end if
j=j+1
wend
end if
worstbaseidx=-1
worstbasehall=0
worstbasedef=-999
best=-999999
i=0
while i<basecnt
key=i*16
if bases(key)<>0 then
tx=bases(key+4)
ty=bases(key+13)
if tx>=4 or ty<>0 then
bases(key+10)=nowtick+240
if tx>bases(key+9)then
bases(key+9)=tx
end if
if ty<>0 then
if bases(key+9)<8 then
bases(key+9)=8
end if
end if
else
if nowtick>bases(key+10)then
bases(key+9)=0
end if
end if
if tx>0 or ty<>0 or nowtick<=bases(key+10)then
aux1=tx
if bases(key+9)>aux1 then
aux1=bases(key+9)
end if
aux2=(aux1*5+3)\4+2
if aux2<4 then
aux2=4
end if
bases(key+8)=aux2
else
if bases(key+2)=32 and armycnt>=10 and sweepmode=0 and(enlivecnt>1 or nowtick<16000)then
bases(key+8)=4
else
bases(key+8)=0
end if
end if
aux1=bases(key+6)
if bases(key+3)<45 or ty<>0 or tx>=16 or tx>=6 and aux1<tx then
bases(key+15)=1
else
if tx=0 then
if nowtick>bases(key+10)-144 then
bases(key+15)=0
end if
end if
end if
aux2=bases(key+8)-aux1
aux3=aux2*10+tx*4
if bases(key+15)<>0 then
aux3=aux3+1000
end if
if ty<>0 then
aux3=aux3+500
end if
if bases(key+3)<60 then
aux3=aux3+300
end if
if tx>0 or ty<>0 or bases(key+8)>0 or bases(key+15)<>0 then
if aux3>best then
best=aux3
worstbaseidx=i
worstbasehall=bases(key)
worstbasedef=aux2
end if
end if
end if
i=i+1
wend
if worstbaseidx>=0 then
key=worstbaseidx*16
homeenstr=bases(key+4)
homeencnt=bases(key+5)
homedefstr=bases(key+6)
defneedstr=bases(key+8)
homeenpeak=bases(key+9)
homethreatuntil=bases(key+10)
homeenid=bases(key+11)
homeenx=bases(key+12)\256
homeeny=bases(key+12)mod 256
proxyid=bases(key+13)
proxyx=bases(key+14)\256
proxyy=bases(key+14)mod 256
homeemerg=bases(key+15)
else
homeemerg=0
defneedstr=0
homeenpeak=0
end if
if macromode=0 then
if raxdonecnt>=1 then
if homeenstr>=4 or proxyid<>0 or homeemerg<>0 or nowtick<=homethreatuntil and homedefstr<defneedstr then
defgold=raxdonecnt*600
if defgold>1200 then
defgold=1200
end if
if milldone<>0 then
defwood=100
end if
deffood=2
else
if nowtick<5800 then
if armycnt<8 then
defgold=500
if milldone<>0 then
defwood=50
end if
deffood=1
end if
end if
end if
end if
end if
if enarchcnt>=8 then
enarchseen=1
end if
k=0
while k<3
tx=lp0
if k=1 then
tx=lp1
end if
if k=2 then
tx=lp2
end if
if tx>0 then
lanestate(k)=tx
lanestate(3+k)=nowtick
else
if nowtick-lanestate(3+k)>360 and lanestate(k)>0 then
lanestate(k)=lanestate(k)\2
lanestate(3+k)=nowtick-180
end if
end if
k=k+1
wend
if armyfrontn>0 then
armycx=armysumx\armyfrontn
armycy=armysumy\armyfrontn
else
armycx=stagex
armycy=stagey
end if
if allyfrontcnt>0 then
allyfrontx=allysumx\allyfrontcnt
allyfronty=allysumy\allyfrontcnt
else
allyfrontx=armycx
allyfronty=armycy
end if
if leadx=0 then
leadx=armycx
leady=armycy
end if
if formn>=3 then
formx=formsumx\formn
formy=formsumy\formn
else
if seatrole=1 and allyfrontcnt>=6 then
formx=(leadx+allyfrontx)\2
formy=(leady+allyfronty)\2
else
formx=(armycx+leadx)\2
formy=(armycy+leady)\2
end if
end if
if nowtick<=30 or sweepmode<>0 and nowtick mod 4=2 or nowtick mod 12=2 then
totalminecap=0
i=0
while i<minecnt
tx=minex(i)
ty=miney(i)
k=minevisit(48+i)
if nowtick-minevisit(i)>900 then
if(k and 6)=6 or(k and 10)=10 or(k and 12)=12 then
minevisit(48+i)=0
k=0
end if
end if
if tilevisible(tx,ty)<>0 then
k=k or 1
aux1=tx-6*sidedir
if aux1<2 then
aux1=2
end if
if aux1>mapdim-3 then
aux1=mapdim-3
end if
if tilevisible(aux1,ty)<>0 then
k=k or 2
end if
aux2=tx+6*sidedir
if aux2<2 then
aux2=2
end if
if aux2>mapdim-3 then
aux2=mapdim-3
end if
if tilevisible(aux2,ty)<>0 then
k=k or 4
end if
aux3=ty+6
if aux3>mapdim-3 then
aux3=ty-6
end if
if tilevisible(tx,aux3)<>0 then
k=k or 8
end if
minevisit(48+i)=k
cnt=0
if(k and 2)<>0 then
cnt=cnt+1
end if
if(k and 4)<>0 then
cnt=cnt+1
end if
if(k and 8)<>0 then
cnt=cnt+1
end if
if cnt>=2 then
minevisit(i)=nowtick
end if
end if
mineok(i)=0
if minegold(i)>0 then
daux=14
if halldonecnt>=2 then
daux=16
end if
k=0
flag=0
while k<hallcnt and flag=0
if ownhalls(24+k)>=2 then
if distance(minex(i),miney(i),ownhalls(12+k)\256,ownhalls(12+k)mod 256)<=daux then
mineok(i)=1
totalminecap=totalminecap+6
flag=1
end if
end if
k=k+1
wend
end if
i=i+1
wend
end if
if minesclassified=0 then
if minecnt>=3 then
minesclassified=1
best=999999
bestidx=-1
i=0
while i<minecnt
dist=distance(minex(i),miney(i),starthx,starthy)
if dist<best then
best=dist
bestidx=i
end if
i=i+1
wend
mainmineidx=bestidx
aux1=0
while aux1<2
best=999999
bestid=-1
bestidx=-1
i=0
while i<minecnt
ty=miney(i)-starthy
if ty<0 then
ty=0-ty
end if
if i<>mainmineidx and ty<=24 and(aux1=0 or i<>nataidx and i<>natbidx)then
j=i+1
while j<minecnt
tx=miney(j)-starthy
if tx<0 then
tx=0-tx
end if
if j<>mainmineidx and tx<=24 and(aux1=0 or j<>nataidx and j<>natbidx)then
k=distance(minex(i),miney(i),minex(j),miney(j))
if k<=16 then
dist=distance(minex(i),miney(i),starthx,starthy)+distance(minex(j),miney(j),starthx,starthy)
if dist<best then
best=dist
bestid=i
bestidx=j
end if
end if
end if
j=j+1
wend
end if
i=i+1
wend
if aux1=0 then
nataidx=bestid
natbidx=bestidx
if nataidx>=0 and natbidx>=0 then
zzrparg0=minex(nataidx)
zzrparg1=minex(natbidx)
zzrparg2=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>177
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<0
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>177
end if
if zzrptmp0 then
nathx=-1
else
zzrptmp0=zzrparg2=1
if zzrptmp0 then
zzrptmp0=zzrparg0+zzrparg1>=1
end if
if zzrptmp0 then
nathx=(zzrparg0+zzrparg1-1)\2
else
zzrptmp0=zzrparg2=-1
if zzrptmp0 then
zzrptmp0=zzrparg0+zzrparg1<=353
end if
if zzrptmp0 then
nathx=(zzrparg0+zzrparg1)\2
else
nathx=-1
end if
end if
end if
if nathx<0 then
nathx=(minex(nataidx)+minex(natbidx))\2
end if
nathy=(miney(nataidx)+miney(natbidx))\2
end if
else
outaidx=bestid
outbidx=bestidx
if outaidx>=0 and outbidx>=0 then
zzrparg0=minex(outaidx)
zzrparg1=minex(outbidx)
zzrparg2=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>177
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<0
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>177
end if
if zzrptmp0 then
outhx=-1
else
zzrptmp0=zzrparg2=1
if zzrptmp0 then
zzrptmp0=zzrparg0+zzrparg1>=1
end if
if zzrptmp0 then
outhx=(zzrparg0+zzrparg1-1)\2
else
zzrptmp0=zzrparg2=-1
if zzrptmp0 then
zzrptmp0=zzrparg0+zzrparg1<=353
end if
if zzrptmp0 then
outhx=(zzrparg0+zzrparg1)\2
else
outhx=-1
end if
end if
end if
if outhx<0 then
outhx=(minex(outaidx)+minex(outbidx))\2
end if
outhy=(miney(outaidx)+miney(outbidx))\2
end if
end if
aux1=aux1+1
wend
end if
end if
hasnathall=0
nathalldone=0
hasouthall=0
outhalldone=0
i=0
while i<hallcnt
if nataidx>=0 then
if distance(ownhalls(12+i)\256,ownhalls(12+i)mod 256,nathx,nathy)<=14 then
hasnathall=1
if ownhalls(24+i)>=2 then
nathalldone=1
end if
end if
end if
if outaidx>=0 then
if distance(ownhalls(12+i)\256,ownhalls(12+i)mod 256,outhx,outhy)<=14 then
hasouthall=1
if ownhalls(24+i)>=2 then
outhalldone=1
end if
end if
end if
i=i+1
wend
if macromode=0 then
if nowtick>=nextallytgttick then
nextallytgttick=nowtick+24
allytgtid=alliedcombattarget(starthx,starthy)
allytgtx=0
allytgty=0
if allytgtid<>0 then
k=obsindexof(allytgtid)
flag=0
if k>=0 then
if relation(obsowner(k))=2 then
allytgtx=obsx(k)
allytgty=obsy(k)
flag=1
end if
end if
if flag=0 then
allytgtid=0
end if
end if
end if
end if
if macromode=0 then
if ehcnt=0 then
if nowtick>=24 then
k=0
while k<3
j=enemyoffset+k
if enlive(j)<>0 then
if ehcnt<24 then
enemyhalls(ehcnt)=0-(j+1)
enemyhalls(24+ehcnt)=j
enemyhalls(48+ehcnt)=enlive(8+j)*256+enlive(16+j)
enemyhalls(72+ehcnt)=0
enemyhalls(96+ehcnt)=1
ehcnt=ehcnt+1
end if
end if
k=k+1
wend
end if
end if
end if
if macromode=0 then
i=0
while i<ehcnt
if enemyhalls(96+i)<>0 then
owner=enemyhalls(24+i)
flag=0
if owner<0 or owner>=8 then
flag=1
else
if enlive(owner)=0 then
flag=1
end if
end if
if flag<>0 then
enemyhalls(96+i)=0
else
tx=enemyhalls(48+i)\256
ty=enemyhalls(48+i)mod 256
if tilevisible(tx,ty)<>0 then
if tilevisible(tx+3,ty)<>0 then
if tilevisible(tx,ty+2)<>0 then
if tilevisible(tx+3,ty+2)<>0 then
if nowtick-enemyhalls(72+i)>6 then
if enemyhalls(i)<0 then
enemyhalls(96+i)=0
else
if obsindexof(enemyhalls(i))<0 then
enemyhalls(96+i)=0
end if
end if
end if
end if
end if
end if
end if
end if
end if
i=i+1
wend
k=0
while k<3
j=enemyoffset+k
if enlive(j)<>0 then
flag=0
i=0
while i<ehcnt and flag=0
if enemyhalls(96+i)<>0 then
if enemyhalls(24+i)=j then
enlive(8+j)=enemyhalls(48+i)\256
enlive(16+j)=enemyhalls(48+i)mod 256
enlive(24+j)=0
flag=1
end if
end if
i=i+1
wend
if flag=0 then
if enlive(24+j)=0 then
tx=enlive(8+j)
ty=enlive(16+j)
if tilevisible(tx,ty)<>0 then
if nowtick-enlive(32+j)>6 then
enlive(24+j)=1
if j=focusenemy then
if opphase=3 then
if nowtick<18000 or enlivecnt<=1 then
opphase=4
ophuntuntil=nowtick+120
end if
end if
end if
end if
end if
end if
end if
end if
k=k+1
wend
end if
if macromode=0 then
i=0
while i<2
drow=i*48
owner=-1
if i<allycnt then
owner=allies(i)
end if
if peers(drow+0)<>owner or nowtick=0 and peers(drow+3)=0 then
j=0
while j<48
peers(drow+j)=0
j=j+1
wend
peers(drow+0)=owner
peers(drow+4)=-1000
peers(drow+5)=-1
peers(drow+18)=-1
peers(drow+44)=-1000
peers(drow+45)=-1000
peers(drow+35)=-1
peers(drow+36)=-1
peers(drow+37)=-1
if owner>=0 then
peers(drow+2)=allies(4+i)
end if
end if
if owner>=0 then
peers(drow+3)=nowtick
if peers(drow+20)>0 and nowtick-peers(drow+26)>144 then
peers(drow+20)=0
peers(drow+25)=0
end if
if peers(drow+17)>0 and nowtick-peers(drow+17)>96 then
peers(drow+17)=0
end if
end if
i=i+1
wend
if mailboxcount()>8 then
tac(4094)=1
end if
cnt=0
while mailboxcount()>0 and cnt<8
mail$=pullmailbox$()
mailfrom=mailboxid()
if tac(4094)=0 then
if mailfrom>=0 then
if mailfrom<8 then
if mailfrom<>selfseat then
if relation(mailfrom)=3 then
drow=-1
if allycnt>=1 and mailfrom=allies(0)then
drow=0
end if
if allycnt>=2 and mailfrom=allies(1)then
drow=48
end if
if drow>=0 then
k=mailfrom mod 3
flag=0
peers(drow+47)=0
if mail$="H2 HI"then
peers(drow+1)=peers(drow+1)or 1
if peers(drow+16)=0 then
call dmpeerh2(mailfrom,0,0)
peers(drow+16)=1
end if
flag=1
end if
if k=1 or nowtick-focusfrommid>192 then
aux1=-1
if mail$="H2 F0"then
aux1=0
end if
if mail$="H2 F1"then
aux1=1
end if
if mail$="H2 F2"then
aux1=2
end if
if aux1>=0 then
peers(drow+1)=peers(drow+1)or 1
peers(drow+18)=aux1
if enlive(enemyoffset+aux1)<>0 then
focuslane=aux1
focusenemy=enemyoffset+aux1
focusfrommid=nowtick
end if
flag=1
end if
end if
if(peers(drow+1)and 1)<>0 then
if mail$="H2 R0"and k=0 or mail$="H2 R1"and k=1 or mail$="H2 R2"and k=2 then
peers(drow+17)=nowtick
if k=0 then
opr0=nowtick
end if
if k=1 then
opr1=nowtick
end if
if k=2 then
opr2=nowtick
end if
flag=1
end if
end if
aux1=-1
if mail$="H2 GO0"then
aux1=0
end if
if mail$="H2 GO1"then
aux1=1
end if
if mail$="H2 GO2"then
aux1=2
end if
if aux1>=0 then
flag=1
if k=1 and(peers(drow+1)and 1)<>0 and tac(4094)=0 and homeemerg=0 and nowtick>=regroupuntil and enlive(enemyoffset+aux1)<>0 then
focuslane=aux1
focusenemy=enemyoffset+aux1
if rvreadycnt>=5 or assaultcnt>=6 or nowtick>=oplaunchtick+480 then
opphase=3
end if
focusfrommid=nowtick
end if
end if
aux1=-1
if mail$="H2 H0"then
aux1=0
end if
if mail$="H2 H1"then
aux1=1
end if
if mail$="H2 H2"then
aux1=2
end if
if aux1>=0 then
if aux1=k then
peers(drow+19)=nowtick+96
if helplane<>aux1 then
helpx=0
helpy=0
end if
helplane=aux1
helpuntil=nowtick+96
flag=1
end if
end if
aux1=-1
if mail$="H2 C0"then
aux1=0
end if
if mail$="H2 C1"then
aux1=1
end if
if mail$="H2 C2"then
aux1=2
end if
if aux1>=0 then
flag=1
if nowtick-enlive(32+enemyoffset+aux1)>240 then
enlive(24+enemyoffset+aux1)=1
end if
end if
if flag=0 then
if len(mail$)=21 then
if asc(mid$(mail$,1,1))=76 and asc(mid$(mail$,2,1))=84 then
aux1=asc(mid$(mail$,3,1))
aux2=0
if aux1=83 then
aux2=1
end if
if aux1=69 then
aux2=2
end if
if aux1=72 then
aux2=3
end if
if aux1=77 then
aux2=4
end if
if aux2>0 then
call ltparsedigits(4,3)
tx=subbest
call ltparsedigits(7,3)
ty=subbest
call ltparsedigits(10,3)
ux=subbest
call ltparsedigits(13,3)
uy=subbest
call ltparsedigits(16,6)
aux3=subbest
if tx>0 and tx<mapdim and ty>0 and ty<mapdim and ux>0 and ux<mapdim and uy>0 and uy<mapdim and aux3>=0 then
peers(drow+1)=peers(drow+1)or 2
peers(drow+20)=aux2
peers(drow+21)=tx
peers(drow+22)=ty
peers(drow+23)=ux
peers(drow+24)=uy
peers(drow+25)=aux3
peers(drow+26)=nowtick
flag=1
end if
end if
end if
end if
end if
if flag=0 then
aux1=-1
aux2=-1
if mail$="Attack top"then
aux1=1
aux2=0
end if
if mail$="Attack mid"then
aux1=1
aux2=1
end if
if mail$="Attack bot"then
aux1=1
aux2=2
end if
if mail$="Defend top"then
aux1=2
aux2=0
end if
if mail$="Defend mid"then
aux1=2
aux2=1
end if
if mail$="Defend bot"then
aux1=2
aux2=2
end if
if mail$="Hold top"or mail$="Move top"then
aux1=0
aux2=0
end if
if mail$="Hold mid"or mail$="Move mid"then
aux1=0
aux2=1
end if
if mail$="Hold bot"or mail$="Move bot"then
aux1=0
aux2=2
end if
if mail$="Fall back"then
aux1=4
aux2=seatrole
end if
if aux1>=0 then
peers(drow+1)=peers(drow+1)or 4
if aux1=1 then
tx=enlive(8+enemyoffset+aux2)
ty=enlive(16+enemyoffset+aux2)
else
if aux1=0 then
tx=mapdim\2-12*sidedir
ty=43+46*aux2
else
tx=starthx+10*sidedir
ty=43+46*aux2
j=0
while j<allycnt
if allies(j)mod 3=aux2 then
tx=allies(4+j)\256+10*sidedir
ty=allies(4+j)mod 256
end if
j=j+1
wend
end if
end if
if tx>0 and tx<mapdim and ty>0 and ty<mapdim then
peers(drow+5)=aux1
peers(drow+6)=tx
peers(drow+7)=ty
peers(drow+8)=nowtick
peers(drow+9)=nowtick+192
end if
end if
end if
end if
end if
end if
end if
end if
end if
cnt=cnt+1
wend
if mailboxcount()>0 then
tac(4094)=1
else
tac(4094)=0
end if
h2a0=0
h2a1=0
h2a2=0
i=0
while i<2
drow=i*48
owner=peers(drow+0)
if owner>=0 and(peers(drow+1)and 1)<>0 then
if owner mod 3=0 then
h2a0=1
end if
if owner mod 3=1 then
h2a1=1
end if
if owner mod 3=2 then
h2a2=1
end if
end if
i=i+1
wend
solomode=0
if h2a0+h2a1+h2a2=0 and nowtick>=240 then
solomode=1
end if
if nowtick mod 4=0 then
cnt=mappingcount()
dj=peers(4)
dk=peers(48+4)
i=cnt-1
bestidx=0
while i>=0 and bestidx<12
owner=mappingplayer(i)
if owner>=0 then
if owner<>selfseat then
if relation(owner)=3 then
aux1=mappingtick(i)
if nowtick>=aux1 and nowtick-aux1<=95 then
drow=-1
aux2=-1000
if allycnt>=1 and owner=allies(0)then
drow=0
aux2=peers(4)
end if
if allycnt>=2 and owner=allies(1)then
drow=48
aux2=peers(48+4)
end if
if drow>=0 and aux1>aux2 then
tx=mappingx(i)
ty=mappingy(i)
kind=mappingkind(i)
if tx>0 and tx<mapdim and ty>0 and ty<mapdim and kind>=0 and kind<=6 then
peers(drow+1)=peers(drow+1)or 4
peers(drow+47)=0
if drow=0 and aux1>dj then
dj=aux1
end if
if drow>0 and aux1>dk then
dk=aux1
end if
if kind=5 then
if nowtick-tac(4052)<=96 or nowtick-lastpingtick<=96 then
peers(drow+10)=nowtick+96
end if
end if
if kind=6 then
peers(drow+17)=0
peers(drow+20)=0
peers(drow+25)=0
peers(drow+10)=0
peers(drow+11)=nowtick+192
peers(drow+12)=tx*256+ty
if owner mod 3=0 then
opr0=0
end if
if owner mod 3=1 then
opr1=0
end if
if owner mod 3=2 then
opr2=0
end if
end if
if kind=3 then
peers(drow+13)=nowtick+192
peers(drow+14)=tx*256+ty
tac(4053)=tx
tac(4054)=ty
tac(4055)=nowtick+192
rxcode=8*(owner+1)+3
end if
if kind=4 then
flag=0
if formx>0 then
if distance(tx,ty,formx,formy)<=24 then
flag=1
end if
end if
if flag=0 and atkx>0 then
if distance(tx,ty,atkx,atky)<=24 then
flag=1
end if
end if
if flag=0 and oprvx>0 then
if distance(tx,ty,oprvx,oprvy)<=24 then
flag=1
end if
end if
if flag=0 then
if distance(tx,ty,starthx,starthy)<=28 then
flag=1
end if
end if
if flag=0 and opphase>=2 and(sidedir=1 and tx<mapdim\2 or sidedir=-1 and tx>mapdim\2)then
flag=1
end if
if flag<>0 then
peers(drow+15)=nowtick+144
peers(drow+5)=4
peers(drow+6)=tx
peers(drow+7)=ty
peers(drow+8)=aux1
peers(drow+9)=nowtick+144
rxcode=8*(owner+1)+4
end if
end if
if kind=0 or kind=1 or kind=2 then
aux3=peers(drow+5)
flag=1
if peers(drow+8)=aux1 and aux3>kind then
flag=0
end if
if flag<>0 then
peers(drow+5)=kind
peers(drow+6)=tx
peers(drow+7)=ty
peers(drow+8)=aux1
if kind=0 then
peers(drow+9)=nowtick+144
end if
if kind=1 then
peers(drow+9)=nowtick+240
end if
if kind=2 then
peers(drow+9)=nowtick+288
end if
rxcode=8*(owner+1)+kind
end if
end if
end if
end if
end if
end if
end if
end if
i=i-1
bestidx=bestidx+1
wend
peers(4)=dj
peers(48+4)=dk
end if
if nowtick>tac(4055)then
tac(4053)=0
tac(4054)=0
end if
if nowtick>tac(4090)then
tac(4084)=-1
tac(4085)=-1
tac(4091)=0
end if
if homeemerg<>0 then
if tac(4085)=0 or tac(4085)=1 then
tac(4084)=-1
tac(4085)=-1
tac(4090)=0
end if
end if
best=-1
bestidx=-1
dk=0
i=0
while i<2
drow=i*48
owner=peers(drow+0)
kind=peers(drow+5)
if owner>=0 and kind>=0 and nowtick<=peers(drow+9)then
aux1=0
if kind=4 then
aux1=50
end if
if kind=2 then
aux1=40
end if
if kind=1 then
aux1=20
end if
if kind=0 then
aux1=10
end if
if aux1>best then
best=aux1
bestidx=i
dk=0
end if
end if
aux2=peers(drow+20)
if owner>=0 and(aux2=1 or aux2=2 or aux2=3)and nowtick-peers(drow+26)<=144 then
aux1=9
if aux2=2 then
aux1=18
end if
if aux1>best then
best=aux1
bestidx=i
dk=1
end if
end if
i=i+1
wend
if bestidx>=0 then
drow=bestidx*48
owner=peers(drow+0)
if dk=0 then
kind=peers(drow+5)
tx=peers(drow+6)
ty=peers(drow+7)
aux1=peers(drow+9)
else
aux2=peers(drow+20)
kind=0
if aux2=2 then
kind=1
end if
tx=peers(drow+21)
ty=peers(drow+22)
aux1=peers(drow+26)+144
end if
if kind=4 then
if opphase>=3 then
opphase=1
opbarriersince=0
freshrv=0
end if
if regroupuntil<nowtick+144 then
regroupuntil=nowtick+144
end if
ux=starthx+16*sidedir
uy=starthy
if nataidx>=0 and hasnathall<>0 then
ux=nathx+6*sidedir
uy=nathy
end if
if sidedir=1 and tx<mapdim\2 or sidedir=-1 and tx>mapdim\2 then
ux=tx
uy=ty
end if
if ux<6 then
ux=6
end if
if ux>mapdim-6 then
ux=mapdim-6
end if
if uy<6 then
uy=6
end if
if uy>mapdim-6 then
uy=mapdim-6
end if
oprvx=ux
oprvy=uy
tac(4059)=0
if tac(4085)<>4 or tac(4084)<>owner then
tac(4084)=owner
tac(4085)=4
tac(4086)=ux
tac(4087)=uy
tac(4088)=ux
tac(4089)=uy
tac(4090)=nowtick+144
tac(4091)=1
tac(4093)=4
call queueping(5,ux,uy,30)
end if
end if
if kind=2 and homeemerg=0 then
if tac(4085)<>2 or tac(4084)<>owner or distance(tx,ty,tac(4086),tac(4087))>6 then
tac(4084)=owner
tac(4085)=2
tac(4086)=tx
tac(4087)=ty
tac(4088)=tx
tac(4089)=ty
tac(4090)=aux1
tac(4091)=1
tac(4093)=2
helplane=owner mod 3
helpx=tx
helpy=ty
helpuntil=aux1
call queueping(5,tx,ty,30)
end if
end if
if kind=1 and homeemerg=0 and nowtick>=regroupuntil and tac(4094)=0 then
flag=1
if tilevisible(tx,ty)=0 then
if sidedir=1 and tx>mapdim-48 or sidedir=-1 and tx<48 then
flag=0
end if
end if
if nowtick<=tac(4055)then
if distance(tx,ty,tac(4053),tac(4054))<=8 then
flag=0
end if
end if
if entwrid<>0 and catcnt=0 then
if distance(entwrx,entwry,tx,ty)<=14 then
flag=0
end if
end if
aux2=soldcnt*100+archcnt*194+knightcnt*323+catcnt*300
if peers(drow+20)=1 or peers(drow+20)=2 then
aux3=peers(drow+25)
daux=peers(drow+27)*250
if aux3>daux then
aux3=daux
end if
aux2=aux2+aux3
end if
dval=nearfoes*140
if assaultcnt<6 or rvreadycnt<5 and assaultcnt<10 or homeenstr>0 and homedefstr<defneedstr or aux2*5<dval*6 then
flag=0
end if
ux=tx-8*sidedir
uy=ty
if ux<6 then
ux=6
end if
if ux>mapdim-6 then
ux=mapdim-6
end if
if tac(4084)<>owner or tac(4085)<>1 or distance(tx,ty,tac(4086),tac(4087))>6 then
tac(4084)=owner
tac(4085)=1
tac(4086)=tx
tac(4087)=ty
tac(4088)=ux
tac(4089)=uy
tac(4090)=aux1
if flag<>0 then
tac(4091)=1
tac(4093)=1
atkx=tx
atky=ty
opphase=3
call queueping(5,tx,ty,25)
else
tac(4091)=-1
tac(4093)=6
daux=1
if sidedir=1 and tx>mapdim\2+20 or sidedir=-1 and tx<mapdim\2-20 then
daux=0
end if
if nowtick<=tac(4055)then
if distance(ux,uy,tac(4053),tac(4054))<=8 then
daux=0
end if
end if
if daux<>0 and opphase<3 and assaultcnt>=3 then
oprvx=ux
oprvy=uy
end if
call queueping(6,tx,ty,25)
end if
end if
end if
if kind=0 and homeemerg=0 and nowtick>=regroupuntil and tac(4094)=0 then
flag=1
if nowtick<=tac(4055)then
if distance(tx,ty,tac(4053),tac(4054))<=8 then
flag=0
end if
end if
if flag<>0 and(tac(4084)<>owner or tac(4085)<>0 or distance(tx,ty,tac(4086),tac(4087))>6)then
tac(4084)=owner
tac(4085)=0
tac(4086)=tx
tac(4087)=ty
tac(4088)=tx
tac(4089)=ty
tac(4090)=aux1
tac(4091)=1
tac(4093)=0
if opphase<3 then
oprvx=tx
oprvy=ty
end if
call queueping(5,tx,ty,20)
end if
end if
end if
if nowtick>helpuntil then
helplane=-1
helpx=0
helpy=0
end if
if helplane>=0 and helpx=0 then
j=0
while j<allycnt
if allies(j)mod 3=helplane then
helpx=allies(4+j)\256
helpy=allies(4+j)mod 256
end if
j=j+1
wend
end if
if nowtick>planuntil then
plan=0
end if
if plan=1 and nowtick>=5000 then
plan=0
end if
if nowtick mod 48=24 then
aux1=homeenstr
if nowtick>=2000 and nowtick<15000 then
if allyenstr0>aux1 then
aux1=allyenstr0
end if
if allyenstr1>aux1 then
aux1=allyenstr1
end if
end if
aux2=0
if encrosseduntil>nowtick then
aux2=1
end if
costf=0
i=0
while i<ehcnt
if enemyhalls(96+i)<>0 and enemyhalls(i)>0 and enemyhalls(24+i)=focusenemy and nowtick-enemyhalls(72+i)<=192 then
costf=costf+1
end if
i=i+1
wend
best=0
bestidx=0
if nowtick<5000 and(proxyid<>0 or aux1>=8 and aux2<>0)then
cnt=9
if homeemerg<>0 then
cnt=11
end if
if cnt>best then
best=cnt
bestidx=1
end if
end if
if aux2<>0 and(aux1>=12 or nearfoes>=10)then
cnt=7
if aux1>=16 then
cnt=cnt+2
end if
if nearfoes>=12 then
cnt=cnt+2
end if
if cnt>best then
best=cnt
bestidx=2
end if
end if
if ecatcnt>=2 or ecatcnt>=1 and eclcnt>=1 or enmageseen<>0 then
cnt=7
if enmageseen<>0 then
cnt=cnt+2
end if
if ecatcnt>=3 then
cnt=cnt+1
end if
if cnt>best then
best=cnt
bestidx=3
end if
end if
if enarchcnt>=8 and enarchcnt*2>=esoldcnt*3 then
cnt=6
if enarchcnt>=12 then
cnt=8
end if
if cnt>best then
best=cnt
bestidx=4
end if
end if
if entwrcnt>=2 and entwrid<>0 and(entwrx-mapdim\2)*sidedir>=0 then
cnt=5
if entwrcnt>=4 then
cnt=7
end if
if cnt>best then
best=cnt
bestidx=5
end if
end if
if nowtick<=8640 and costf>=2 or nowtick<=14400 and costf>=3 then
cnt=5
if costf>=3 then
cnt=7
end if
if cnt>best then
best=cnt
bestidx=6
end if
end if
if bestidx>0 then
if bestidx=plan or bestidx=pending or bestidx=1 and homeemerg<>0 then
plan=bestidx
planuntil=nowtick+192
end if
pending=bestidx
else
pending=0
end if
end if
costg=0
if homeemerg<>0 or proxyid<>0 or hallcrisis<>0 or homeenstr>0 and homedefstr<defneedstr then
costg=1
end if
costw=0
aux1=nearown
if aux1<4 then
aux1=4
end if
aux2=8
if rxcode mod 8=3 or nowtick<=tac(4055)then
aux2=6
end if
if nearfoes>=aux2 and nearfoes*4>=aux1*5 then
costw=1
end if
if homeemerg<>0 or nowtick<regroupuntil then
tac(4078)=0
tac(4080)=0
end if
if nowtick>=2016 and nowtick mod 48=12 and homeemerg=0 and allycnt>0 then
bestidx=0
tx=starthx
ty=starthy
di=0
dj=0
i=0
while i<2
drow=i*48
owner=peers(drow+0)
if owner>=0 then
aux1=peers(drow+39)
aux2=peers(drow+27)
aux3=peers(drow+29)
k=peers(drow+31)
cnt=peers(drow+28)
dval=peers(drow+30)
daux=peers(drow+32)
key=peers(drow+33)
flag=0
if peers(drow+42)>key and key>0 then
flag=1
end if
if peers(drow+43)-aux2>=3 and(i=0 and allyenstr0>=4 or i=1 and allyenstr1>=4)then
flag=1
end if
if flag<>0 and dj=0 then
dj=1
tx=peers(drow+2)\256
ty=peers(drow+2)mod 256
end if
if dj=0 and(aux3>=4 or k>=1)and aux1>=2 and cnt<3 then
dj=2
if peers(drow+35)>0 then
tx=peers(drow+35)
ty=peers(drow+36)
end if
end if
if dj=0 and cnt>=6 and peers(drow+38)>=4 and aux1>=2 and dval=0 and nowtick-peers(drow+40)>192 then
dj=3
if peers(drow+35)>0 then
tx=peers(drow+35)
ty=peers(drow+36)
end if
end if
if dj=0 and aux2>=6 and peers(drow+41)>0 and nowtick-peers(drow+41)>=192 and(entwrcnt>0 or enarchcnt>=5)then
dj=4
if peers(drow+35)>0 then
tx=peers(drow+35)
ty=peers(drow+36)
end if
end if
if aux1>=2 and(key>=2 or daux>=9 and aux2<=2)and peers(drow+38)<=1 then
di=di+1
end if
if dj=0 and cnt>=4 and k>=1 and costg=0 then
dj=6
end if
end if
i=i+1
wend
if dj=0 and di>=2 then
dj=5
end if
bestidx=dj
if nowtick>=tac(4080)then
if bestidx=tac(4079)then
tac(4081)=tac(4081)+1
else
tac(4079)=bestidx
tac(4081)=1
end if
if tac(4081)>=2 then
tac(4078)=bestidx
tac(4080)=nowtick+576
tac(4082)=tx
tac(4083)=ty
end if
end if
end if
if rescueseat>=0 then
aux3=0
if nowtick>rescueuntil or costg<>0 then
aux3=1
end if
if aux3=0 and solomode<>0 and seatrole=1 and homeenstr>=2 then
aux3=1
end if
if aux3=0 and costw<>0 and not(solomode<>0 and seatrole=1)then
aux3=1
end if
if aux3=0 then
if relation(rescueseat)<>3 then
aux3=1
end if
end if
if aux3=0 and nowtick>=reliefborn+144 and nowtick mod 4<2 and allycnt>0 then
if allies(0)=rescueseat and allyhplow0=0 and(allyenstr0<4 or allyenstr0<=allydefstr0)then
aux3=1
end if
if allycnt>=2 and allies(1)=rescueseat and allyhplow1=0 and(allyenstr1<4 or allyenstr1<=allydefstr1)then
aux3=1
end if
end if
if aux3<>0 then
rescueseat=-1
rescuex=0
rescuey=0
rescuehplow=0
reliefleft=0
rescueuntil=nowtick+192
end if
end if
if rescueseat<0 and costg=0 and nowtick>rescueuntil and assaultcnt>=4 and tac(4085)=2 and tac(4084)>=0 and nowtick<=tac(4090)then
ux=tac(4086)
uy=tac(4087)
owner=tac(4084)
aux2=0
if allycnt>=1 and allies(0)=owner then
aux2=allyenstr0
end if
if allycnt>=2 and allies(1)=owner then
aux2=allyenstr1
end if
if distance(starthx,starthy,ux,uy)<=68 then
rescueseat=owner
rescuex=ux
rescuey=uy
rescuehplow=0
reliefleft=4
if assaultcnt<8 then
reliefleft=2
end if
reliefborn=nowtick
if aux2>=4 then
rescueuntil=nowtick+288
else
rescueuntil=nowtick+96
end if
end if
end if
if rescueseat<0 and solomode<>0 and seatrole=1 and nowtick>rescueuntil and nowtick>=4200 and nowtick<15000 and nowtick mod 48=0 and allycnt>0 and tac(101)=0 and costg=0 and homeenstr=0 then
best=0
bestidx=-1
j=0
while j<allycnt and j<2
tx=allyenstr0
ty=allydefstr0
aux1=allyhplow0
aux2=allyenxy0
k=mix0
cnt=role0 mod 8
if j=1 then
tx=allyenstr1
ty=allydefstr1
aux1=allyhplow1
aux2=allyenxy1
k=mix1
cnt=role1 mod 8
end if
owner=0
if cnt<>3 and aux2>0 then
if nowtick<7200 or k\1048576>=1 and(k\512 mod 512>=6 or k mod 512>=4 or k\1048576>=2)then
owner=1
end if
end if
if owner<>0 then
ux=aux2\256
uy=aux2 mod 256
dist=distance(starthx,starthy,ux,uy)
daux=1
if entwrid<>0 then
if distance(entwrx,entwry,ux,uy)<=14 then
daux=0
end if
end if
if dist<=64 and daux<>0 then
if nowtick>=7200 then
zzrparg0=-1
zzrparg1=homeemerg=0 and homeenstr=0
zzrparg2=nathalldone<>0
zzrparg3=-1
zzrparg4=0
zzrparg5=aux1<>0
zzrparg6=tx
zzrparg7=ty
zzrparg8=tac(115)
zzrptmp0=zzrparg0<>0=0
if zzrptmp0=0 then
zzrptmp0=zzrparg1<>0=0
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<>0=0
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg3<>0=0
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg6<4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg6>5400
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg7<0
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg7>1800
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg8<6
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg8>300
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg4<>0=0
if zzrptmp0 then
zzrptmp0=zzrparg6<6
if zzrptmp0=0 then
zzrptmp0=zzrparg8<12
end if
end if
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg6<=zzrparg7
if zzrptmp0 then
zzrptmp0=zzrparg5<>0=0
end if
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg6-zzrparg7>8
end if
if zzrptmp0=0 then
if zzrparg4<>0 then
zzrptmp1=4
else
zzrptmp1=10
end if
zzrptmp0=zzrparg6-zzrparg7>(zzrparg8-zzrptmp1)*2
end if
if zzrptmp0 then
dval=0
else
if zzrparg4<>0 then
if zzrparg8>=8 then
dval=4
else
dval=zzrparg8-4
end if
else
if zzrparg8>=14 then
dval=4
else
dval=zzrparg8-10
end if
end if
end if
else
dval=0
if assaultcnt>=10 and tx>=6 and(tx>ty or aux1<>0)then
dval=4
end if
end if
if dval>best then
best=dval
bestidx=j
rescuex=ux
rescuey=uy
end if
end if
end if
j=j+1
wend
if bestidx>=0 and best>=2 then
rescueseat=allies(bestidx)
rescuehplow=0
reliefleft=best
reliefborn=nowtick
rescueuntil=nowtick+360
end if
end if
aux3=4
if rescueseat<0 and not(solomode<>0 and seatrole=1)and aux3>0 and nowtick>rescueuntil and nowtick>=2000 and nowtick<15000 and nowtick mod 4<2 and allycnt>0 and opphase=3 and assaultcnt>=14 and costg=0 and costw=0 and splitsince<>-1 and earlyraidactive=0 and(h2a0+h2a1+h2a2<2 or enlivecnt<3)then
if obscount<=520 then
flag=1
if seatrole=1 and(lanestate(1)>=16 or homeenstr>=4 or assaultcnt<16 or nearfoes>=6)then
flag=0
end if
if flag<>0 and atkx>0 and formx>0 then
if distance(formx,formy,atkx,atky)<=28 then
flag=0
end if
end if
if flag<>0 then
best=-999999
bestidx=-1
j=0
while j<allycnt and j<2
tx=allyenstr0
ty=allydefstr0
aux1=allyhplow0
aux2=allyenxy0
k=mix0
cnt=role0 mod 8
if j=1 then
tx=allyenstr1
ty=allydefstr1
aux1=allyhplow1
aux2=allyenxy1
k=mix1
cnt=role1 mod 8
end if
owner=0
if cnt<>3 then
if nowtick-censustick<=144 then
if k\1048576>=1 and(k\512 mod 512>=6 or k mod 512>=4 or k\1048576>=2)then
owner=1
end if
else
if nowtick<2400 then
owner=1
end if
end if
end if
dist=allies(j)mod 3
key=0
if cnt=1 or cnt=2 or helplane=dist or dist=0 and h2a0<>0 or dist=1 and h2a1<>0 or dist=2 and h2a2<>0 then
key=1
end if
costf=tx-ty
if owner<>0 and key<>0 and tx>=8 and costf>=4 and costf<=6 and aux2>0 then
ux=allies(4+j)\256
uy=allies(4+j)mod 256
if aux2\256>ux then
ux=ux+6
else
if aux2\256<ux then
ux=ux-6
end if
end if
if ux<4 then
ux=4
end if
if ux>mapdim-4 then
ux=mapdim-4
end if
dist=distance(formx,formy,ux,uy)
id=42
if aux1<>0 then
id=22
end if
if dist<=id then
key=costf-dist\4
if cnt=2 then
key=key+12
end if
if aux1<>0 then
key=key+8
end if
if helplane=allies(j)mod 3 then
key=key+6
end if
if key>best then
best=key
bestidx=j
rescuex=ux
rescuey=uy
rescuehplow=aux1
end if
end if
end if
j=j+1
wend
if bestidx>=0 then
rescueseat=allies(bestidx)
reliefleft=aux3
reliefborn=nowtick
rescueuntil=nowtick+1080
end if
end if
end if
end if
flag=0
if focusenemy<0 or focusenemy>=8 then
flag=1
else
if enlive(focusenemy)=0 or enlive(24+focusenemy)<>0 and opphase<>4 then
flag=1
end if
end if
if opphase=4 then
aux1=0
if nowtick>=ophuntuntil then
aux1=1
end if
if focusenemy>=0 and focusenemy<8 then
if enlive(focusenemy)=0 then
aux1=1
end if
end if
if aux1<>0 then
opphase=3
flag=1
end if
end if
if tac(4085)=1 and tac(4091)=1 and nowtick<=tac(4090)then
ty=tac(4087)
aux1=1
if ty<68 then
aux1=0
end if
if ty>112 then
aux1=2
end if
if enlive(enemyoffset+aux1)<>0 then
focuslane=aux1
focusenemy=enemyoffset+aux1
end if
end if
if(seatrole=1 or solomode<>0 or nowtick-focusfrommid>192 or flag<>0)and(flag<>0 or nowtick>=laneevaltick)then
laneevaltick=nowtick+48
bestidx=-1
best=999999
aux2=999999
aux3=0
costf=8400
if seatrole=1 and costf>5400 then
costf=5400
end if
if nowtick<tac(4058)then
costf=0
end if
if solomode<>0 and nowtick<costf then
j=enemyoffset+seatrole
if enlive(j)<>0 and enlive(24+j)=0 then
bestidx=seatrole
aux3=1
if assaultcnt>=10 and nearfoes<=nearown+2 and nowtick-focusswitchedtick>=240 then
k=0
while k<2
drow=k*48
aux1=peers(drow+20)
if(aux1=1 or aux1=2 or aux1=3)and peers(drow+27)>=4 then
ux=peers(drow+21)
uy=peers(drow+22)
if atkx>0 then
if distance(ux,uy,atkx,atky)<=30 then
dist=1
if uy<68 then
dist=0
end if
if uy>112 then
dist=2
end if
if enlive(enemyoffset+dist)<>0 and enlive(24+enemyoffset+dist)=0 then
bestidx=dist
end if
end if
end if
end if
k=k+1
wend
end if
end if
end if
if aux3=0 then
k=0
while k<3
j=enemyoffset+k
if enlive(j)<>0 and enlive(24+j)=0 then
costf=90
if solomode<>0 then
if k=seatrole then
costf=60
end if
else
if k=1 then
costf=60
end if
end if
if nowtick<tac(4058)and k=focuslane then
costf=costf+60
end if
costf=costf+lanestate(k)*2+distance(armycx,armycy,enlive(8+j),enlive(16+j))\2
if nowtick-lanestate(3+k)>600 then
costf=costf+12
end if
i=0
aux1=0
while i<ehcnt and aux1=0
if enemyhalls(96+i)<>0 and enemyhalls(i)>0 and enemyhalls(24+i)=j and nowtick-enemyhalls(72+i)<=192 then
aux1=1
end if
i=i+1
wend
if aux1<>0 then
costf=costf-45
end if
if k=focuslane then
aux2=costf
end if
if costf<best then
best=costf
bestidx=k
end if
end if
k=k+1
wend
end if
if bestidx<0 then
k=0
while k<3 and bestidx<0
if enlive(enemyoffset+k)<>0 then
bestidx=k
end if
k=k+1
wend
end if
if bestidx>=0 then
aux1=0
if flag<>0 or bestidx=focuslane or aux3<>0 then
aux1=1
else
if nowtick-focusswitchedtick>=240 then
if solomode<>0 then
if best+16<=aux2 then
aux1=1
end if
else
if(focuslane<>1 or nowtick>=7200 or enlive(enemyoffset+1)=0)and best*4<=aux2*3 then
if opphase<3 or lanestate(focuslane)>=36 and distance(armycx,armycy,atkx,atky)>28 then
aux1=1
end if
end if
end if
end if
end if
if aux1<>0 then
if bestidx<>focuslane then
focuslane=bestidx
focusenemy=enemyoffset+bestidx
focusswitchedtick=nowtick
splitsince=0
if opphase=1 or opphase=2 then
opphase=1
opr0=0
opr1=0
opr2=0
opbarriersince=0
freshrv=0
end if
if seatrole=1 and solomode=0 then
call queueping(1,enlive(8+focusenemy),enlive(16+focusenemy),18)
end if
else
focuslane=bestidx
focusenemy=enemyoffset+bestidx
end if
end if
end if
end if
if focusenemy>=0 and focusenemy<8 then
aux1=0
tx=enlive(8+focusenemy)
ty=enlive(16+focusenemy)
best=999999
aux2=0
ux=0
uy=0
bestidx=999999
j=enemyoffset+seatrole
i=0
while i<ehcnt
if enemyhalls(96+i)<>0 then
owner=enemyhalls(24+i)
key=enemyhalls(48+i)
dist=distance(armycx,armycy,key\256,key mod 256)
if owner=focusenemy then
if dist<best then
best=dist
tx=key\256
ty=key mod 256
end if
if enemyhalls(i)>0 and nowtick-enemyhalls(72+i)<=192 then
aux1=1
end if
end if
if owner=j and j<>focusenemy then
if dist<bestidx then
bestidx=dist
ux=key\256
uy=key mod 256
end if
if enemyhalls(i)>0 and nowtick-enemyhalls(72+i)<=192 then
aux2=1
end if
end if
end if
i=i+1
wend
flag=0
if seatrole<>1 and solomode=0 and opphase>=3 and focuslane<>seatrole and enlive(j)<>0 and enlive(24+j)=0 and costg=0 and nowtick>=regroupuntil and rescueseat<0 and ux>0 then
if enlivecnt=2 and armycnt>=16 then
flag=1
end if
if enlivecnt>=3 and armycnt>=28 and nowtick>=16800 and(enlive(24+enemyoffset+1)<>0 or nowtick>=19200)then
flag=1
end if
end if
if splitsince=-1 then
if flag=0 or armycnt<12 or homeenstr>=8 then
splitsince=0
end if
else
if flag<>0 then
if splitsince=0 then
splitsince=nowtick
else
if nowtick-splitsince>=144 then
splitsince=-1
end if
end if
else
splitsince=0
end if
end if
if splitsince=-1 and ux>0 then
atkx=ux
atky=uy
else
atkx=tx
atky=ty
end if
if tac(4085)=1 and tac(4091)=1 and nowtick<=tac(4090)then
atkx=tac(4086)
atky=tac(4087)
end if
if tac(101)<>0 then
if homeemerg<>0 or homeenstr>=8 or nowtick<regroupuntil or enlivecnt<=1 or sweepmode<>0 or nowtick-tac(106)>72 and tac(111)<8 then
tac(101)=0
tac(113)=0
tac(99)=0
else
dk=tac(104)
di=dk mod 180
dj=dk\180
if tac(101)=3 then
if nowtick>=tac(110)then
tac(101)=0
tac(113)=0
tac(99)=0
end if
else
daux=tac(103)
dval=0
if daux>=0 and daux<8 then
if enlive(daux)=0 then
dval=1
end if
end if
if dval=0 then
if tilevisible(di,dj)<>0 then
if tac(102)>0 then
if obsindexof(tac(102))<0 then
dval=1
end if
end if
if dval=0 then
drow=0
flag=0
while drow<ehcnt and flag=0
if enemyhalls(96+drow)<>0 and enemyhalls(drow)>0 then
costf=enemyhalls(48+drow)
if distance(costf\256,costf mod 256,di,dj)<=10 then
tac(102)=enemyhalls(drow)
tac(101)=2
tac(107)=nowtick
flag=1
end if
end if
drow=drow+1
wend
if flag=0 and nowtick-tac(106)>120 then
dval=1
end if
end if
end if
end if
if dval<>0 then
tac(101)=3
tac(110)=nowtick+360
else
if nowtick-tac(107)>=384 then
tac(101)=0
tac(113)=0
tac(99)=0
end if
end if
end if
end if
else
daux=tac(115)
flag=0
if opphase>=3 and splitsince<>-1 and enlivecnt>=2 and sweepmode=0 and homeemerg=0 and homeenstr<4 and rescueseat<0 and nowtick>=18000 and daux>=48 then
flag=1
end if
if flag<>0 then
if tac(99)<=0 then
tac(99)=nowtick
else
if nowtick-tac(99)>=144 then
best=999999
bestidx=-1
di=0
while di<ehcnt
if enemyhalls(96+di)<>0 then
owner=enemyhalls(24+di)
costf=enemyhalls(48+di)
dist=distance(formx,formy,costf\256,costf mod 256)
dval=dist
if owner=focusenemy then
if distance(costf\256,costf mod 256,atkx,atky)<=18 then
dval=dval+400
end if
end if
if dval<best then
best=dval
bestidx=di
end if
end if
di=di+1
wend
if bestidx>=0 then
costf=enemyhalls(48+bestidx)
di=costf\256
dj=costf mod 256
dist=distance(formx,formy,di,dj)
if nowtick<=27864-16*dist or nowtick>=19000 then
tac(100)=tac(100)+1
tac(101)=1
tac(102)=enemyhalls(bestidx)
tac(103)=enemyhalls(24+bestidx)
tac(104)=dj*180+di
tac(105)=enemyhalls(72+bestidx)
tac(106)=nowtick
tac(107)=nowtick
tac(108)=dist
tac(112)=0
dval=daux\3
if dval<16 then
dval=16
end if
if dval>24 then
dval=24
end if
if daux-24<dval then
dval=daux-24
end if
if dval<12 then
dval=12
end if
tac(113)=dval
tac(99)=0
end if
end if
end if
end if
else
tac(99)=0
end if
end if
end if
di=0
i=0
while i<2
drow=i*48
if peers(drow+0)>=0 and(peers(drow+1)and 1)<>0 then
di=di+1
end if
i=i+1
wend
if tac(4059)>0 and(nowtick>tac(4059)or costg<>0 or nowtick<regroupuntil or nowtick<=tac(4055))then
tac(4059)=0
if opphase=3 and assaultcnt<10 and solomode<>0 then
opphase=1
freshrv=0
end if
end if
if solomode<>0 then
if opphase=0 and assaultcnt>=4 then
opphase=1
if seatrole=1 then
tx=starthx+26*sidedir
ty=starthy
else
tx=mapdim\2-28*sidedir
ty=laney
end if
if tx<6 then
tx=6
end if
if tx>mapdim-6 then
tx=mapdim-6
end if
oprvx=tx
oprvy=ty
rvreadycnt=0
freshrv=0
opbarriersince=0
else
if opphase=1 or opphase=2 then
if freshrv=0 then
freshrv=1
else
aux1=0
aux2=0
daux=1
if nowtick<5400 and assaultcnt<10 then
if nowtick<tac(120)and archcnt<3 then
daux=0
end if
end if
if seatrole=1 then
if hasnathall=0 and nowtick<7200 and assaultcnt<14 then
daux=0
end if
if nowtick<6200 and clericcnt=0 and assaultcnt<11 and not(nowtick<tac(120)and archcnt>=3 and assaultcnt>=9)then
daux=0
end if
end if
k=6
if daux<>0 and nowtick>=3800 and assaultcnt>=k and rvreadycnt>=5 and rvreadycnt*2>=assaultcnt then
aux1=1
end if
if(nowtick>=5400 and(seatrole<>1 or nowtick>=7200)or foodused>=unitcap-12)and assaultcnt>=4 and(rvreadycnt>=4 or assaultcnt>=10)then
aux2=1
end if
if assaultcnt>=16 then
aux2=1
end if
if aux1=0 and aux2=0 and seatrole=1 and nowtick>=4200 and nowtick<7200 and nowtick>=tac(4060)and assaultcnt>=6 and rvreadycnt>=5 and nowtick>tac(4055)and entwrid=0 then
flag=1
i=0
while i<2
drow=i*48
tx=peers(drow+35)
if tx>0 and(tx-mapdim\2)*sidedir>=-6 then
flag=0
end if
i=i+1
wend
if flag<>0 and nearfoes*6<=(nearown+rvreadycnt)*5 then
tac(4059)=nowtick+192
tac(4060)=nowtick+576
aux1=1
end if
end if
flag=1
if nowtick<=tac(4055)then
if distance(atkx,atky,tac(4053),tac(4054))<=8 then
flag=0
end if
end if
if flag<>0 and costg=0 and costw=0 and nowtick>=regroupuntil and(aux1<>0 or aux2<>0)then
opphase=3
opbarriersince=0
call queueping(1,atkx,atky,20)
end if
end if
else
if opphase=3 then
flag=0
if costw<>0 then
flag=1
end if
if assaultcnt<5 and enlivecnt>=2 and(visenhallid=0 or distance(formx,formy,visenhallx,visenhally)>18)then
if opbarriersince=0 then
opbarriersince=nowtick
else
if nowtick-opbarriersince>=96 then
flag=1
end if
end if
else
opbarriersince=0
end if
if flag<>0 then
opphase=1
opbarriersince=0
regroupuntil=nowtick+192
tx=formx-10*sidedir
ty=formy
if nataidx>=0 and hasnathall<>0 then
if sidedir=1 and tx<nathx+6 or sidedir=-1 and tx>nathx-6 then
tx=nathx+6*sidedir
ty=nathy
end if
end if
if tx<=0 then
tx=stagex
ty=stagey
end if
if tx<6 then
tx=6
end if
if tx>mapdim-6 then
tx=mapdim-6
end if
if ty<6 then
ty=6
end if
if ty>mapdim-6 then
ty=mapdim-6
end if
oprvx=tx
oprvy=ty
rvreadycnt=0
freshrv=0
call queueping(4,oprvx,oprvy,40)
end if
end if
end if
end if
else
if focusenemy>=0 and focusenemy<8 then
oprvx=mapdim\2-16*sidedir
if focuslane=1 then
oprvy=89+(seatrole-1)*4
else
oprvy=enlive(16+focusenemy)+(seatrole-1)*4
end if
if oprvnudge=1 or oprvnudge=5 then
oprvy=oprvy-4
end if
if oprvnudge=2 or oprvnudge=6 or oprvnudge=7 then
oprvy=oprvy+4
end if
if oprvnudge=3 or oprvnudge=5 or oprvnudge=6 then
oprvx=oprvx-4*sidedir
end if
if oprvnudge=4 or oprvnudge=7 then
oprvx=oprvx+4*sidedir
end if
if oprvx<6 then
oprvx=6
end if
if oprvx>mapdim-6 then
oprvx=mapdim-6
end if
if oprvy<6 then
oprvy=6
end if
if oprvy>mapdim-6 then
oprvy=mapdim-6
end if
end if
if opphase=0 and(nowtick>=oplaunchtick-600 and assaultcnt>=4 or assaultcnt>=12)then
opphase=1
opr0=0
opr1=0
opr2=0
opbarriersince=0
end if
if opphase=1 or opphase=2 then
flag=0
if homeemerg=0 and nowtick>=regroupuntil and rvreadycnt>=5 and(rvreadycnt*2>=assaultcnt or rvreadycnt>=8)then
flag=1
end if
if seatrole=0 then
if flag<>0 then
opr0=nowtick
else
opr0=0
end if
end if
if seatrole=1 then
if flag<>0 then
opr1=nowtick
else
opr1=0
end if
end if
if seatrole=2 then
if flag<>0 then
opr2=nowtick
else
opr2=0
end if
end if
if opr0>0 and nowtick-opr0>96 then
opr0=0
end if
if opr1>0 and nowtick-opr1>96 then
opr1=0
end if
if opr2>0 and nowtick-opr2>96 then
opr2=0
end if
aux1=0
if opr0>0 then
aux1=aux1+1
end if
if opr1>0 then
aux1=aux1+1
end if
if opr2>0 then
aux1=aux1+1
end if
daux=di+1
aux2=0
if aux1>=daux and nowtick>=oplaunchtick or di=1 and flag<>0 and nowtick>=oplaunchtick+96 or aux1>=2 and flag<>0 and allyrvcnt>=5 and nowtick>=oplaunchtick or flag<>0 and allyrvcnt>=8 and nowtick>=oplaunchtick+240 then
aux2=1
end if
if opphase=1 then
if aux2<>0 and homeemerg=0 and nowtick>=regroupuntil then
opphase=2
opbarriersince=nowtick
end if
else
if aux2=0 or homeemerg<>0 or nowtick<regroupuntil then
opphase=1
opbarriersince=0
end if
end if
if opphase=2 and nowtick-opbarriersince>=48 or nowtick>=oplaunchtick+1080 and rvreadycnt>=6 and homeemerg=0 and nowtick>=regroupuntil then
opphase=3
if seatrole=1 then
i=0
while i<2
drow=i*48
owner=peers(drow+0)
if owner>=0 and(peers(drow+1)and 1)<>0 then
call dmpeerh2(owner,4,focuslane)
end if
i=i+1
wend
call queueping(1,atkx,atky,22)
end if
end if
end if
end if
solofund=0
aux3=720
if churchid<>0 then
banksince=-1
end if
if aux3>0 and banksince>=0 then
k=4
if seatrole=1 and k<8 then
k=8
end if
flag=0
if(solomode<>0 or tac(4078)=3)and nowtick>=1200 and hasnathall<>0 and raxcnt>=2 and raxdonecnt>=1 and milldone<>0 and churchid=0 and planchurch=0 and not(pendbldkind=6 and nowtick<pendblduntil)and busysites<3 and costg=0 and homeenstr<4 and assaultcnt>=k then
flag=1
end if
if flag<>0 and banksince=0 then
banksince=nowtick
end if
if banksince>0 and nowtick-banksince>=aux3 then
banksince=-1
end if
if flag<>0 and banksince>0 and freefood+foodcoming>2 then
solofund=1
end if
end if
end if
if macromode=0 then
daux=16
if solomode<>0 then
daux=16
if halldonecnt>=2 then
daux=32
end if
if halldonecnt>=3 then
daux=46
end if
if halldonecnt>=4 then
daux=54
end if
if nowtick>=20160 and daux>38 then
daux=38
end if
if nowtick>=25920 and daux>32 then
daux=32
end if
else
if halldonecnt>=2 then
daux=30
end if
if halldonecnt>=3 then
daux=38
end if
if halldonecnt>=4 then
daux=42
end if
if nowtick>=20160 and daux>34 then
daux=34
end if
if nowtick>=25920 and daux>30 then
daux=30
end if
end if
if nowtick>=14400 and halldonecnt>=2 and daux>=16 then
di=daux
if di>48 then
di=48
end if
dj=tac(3464)
if dj<6 then
dj=6
end if
if dj>22 then
dj=22
end if
zzrparg0=di
zzrparg1=totalminecap
zzrparg2=dj
zzrparg3=busysites+repairercnt
zzrptmp0=zzrparg0<16
if zzrptmp0=0 then
zzrptmp0=zzrparg0>48
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<0
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>288
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<0
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>22
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg3<0
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg3>300
end if
if zzrptmp0 then
dk=0
else
zzrptmp0=zzrparg0<=20
if zzrptmp0=0 then
zzrptmp0=zzrparg1+zzrparg2+zzrparg3>=zzrparg0
end if
if zzrptmp0 then
dk=zzrparg0
else
if zzrparg1+zzrparg2+zzrparg3<20 then
dk=20
else
dk=zzrparg1+zzrparg2+zzrparg3
end if
end if
end if
if dk>0 and dk<daux then
daux=dk
end if
end if
peontargetnow=daux
tac(3465)=daux
rax1holdg=0
rax1holdw=0
sol1holdg=0
sol1holdf=0
if raxcnt+planraxcnt=0 and peoncnt+peonqueued>=7 then
rax1holdg=600
rax1holdw=500
end if
if raxcnt+planraxcnt>=1 and soldcnt+soldqueued=0 and farmdonecnt=0 and hallcnt<=1 then
sol1holdf=1
if peoncnt+peonqueued>=9 or raxdonecnt>=1 or nowtick>=1200 then
sol1holdg=400
end if
end if
di=0
if peoncnt+peonqueued<peontargetnow and not(farmdonecnt=0 and hallcnt<=1 and peoncnt+peonqueued>=9)then
di=halldonecnt
end if
dk=0
if churchdone<>0 then
dk=dk+1
end if
if church2done<>0 then
dk=dk+1
end if
tac(3452)=di
tac(3453)=raxdonecnt
tac(3454)=dk
drow=raxdonecnt+di+dk
dkey=obsqueuedfood+pendingfood
zzrparg0=foodcap
zzrparg1=foodused
zzrparg2=incoming540
zzrparg3=dkey
zzrparg4=di
zzrparg5=raxdonecnt
zzrparg6=dk
zzrptmp0=zzrparg1+zzrparg3+zzrparg4+zzrparg5+zzrparg6
zzrptmp1=zzrparg0+zzrparg2
zzrptmp2=zzrptmp1>=300
if zzrptmp2=0 then
zzrptmp2=zzrptmp1>=zzrptmp0
end if
if zzrptmp2 then
dval=0
else
if zzrptmp0>=300 then
dval=(303-zzrptmp1)\4
else
dval=(zzrptmp0-zzrptmp1+3)\4
end if
end if
dval=dval-farmp540
if dval<0 then
dval=0
end if
farmneed=dval
if drow>=4 and halldonecnt>=2 then
zzrparg0=foodused+dkey+drow+3
zzrparg1=foodcap+incoming576
zzrptmp0=zzrparg1>=300
if zzrptmp0=0 then
zzrptmp0=zzrparg1>=zzrparg0
end if
if zzrptmp0 then
farmneed=0
else
if zzrparg0>=300 then
farmneed=(303-zzrparg1)\4
else
farmneed=(zzrparg0-zzrparg1+3)\4
end if
end if
farmneed=farmneed-farmp576
if farmneed<0 then
farmneed=0
end if
if dval>farmneed then
farmneed=dval
end if
end if
if raxcnt+planraxcnt=0 and freefood>2 then
farmneed=0
else
if hallcnt<=1 and raxcnt<=1 then
if freefood+incoming540+farmp540*4>2 then
farmneed=dval
end if
if raxcnt+planraxcnt>=1 and farmcnt+planfarmcnt+farmp540=0 and peoncnt+peonqueued>=8 and farmneed<1 then
farmneed=1
end if
end if
end if
if foodcap+incoming576+farmp576*4>=unitcap then
farmneed=0
end if
drank=1+(drow+1)\2
if drank<2 then
drank=2
end if
if drank>9 then
drank=9
end if
tac(3459)=drank
if farmneed>0 and tac(3461)<drank then
dval=1
if farmneed>=2 and raxdonecnt>=3 and halldonecnt>=2 and ownunits<=130 and tac(3461)+1<drank then
dval=2
end if
farmgold=500*dval
farmwood=300*dval
else
farmgold=0
farmwood=0
end if
catholdg=0
catholdw=0
catholdf=0
daux=0
if catprioack<2 and milldone<>0 and smithdone<>0 and tac(115)>=6 and homeemerg=0 and homeenstr<6 and freefood>=1 and committedbodies<264 and catcnt+catqueued<2 then
daux=1
end if
dval=480
if catprioack>=1 then
dval=360
end if
if catholdrax<>0 then
flag=0
if daux<>0 and nowtick-catholdsince<dval then
i=0
while i<raxcnt and flag=0
if ownbarracks(i)=catholdrax and ownbarracks(16+i)>=2 then
flag=1
end if
i=i+1
wend
end if
if flag=0 then
catholdrax=0
catholdretry=nowtick+144
end if
end if
if catholdrax=0 and daux<>0 and nowtick>=catholdretry then
best=999999
bestid=0
i=0
while i<raxcnt
if ownbarracks(16+i)>=2 then
id=ownbarracks(i)
k=trainingcount(id)
dist=9999
if k=0 then
dist=0
else
if k=1 then
dist=trainingticks(id)
end if
end if
if dist<=96 then
if dist<best or dist=best and(bestid=0 or id<bestid)then
best=dist
bestid=id
end if
end if
end if
i=i+1
wend
if bestid<>0 then
catholdrax=bestid
catholdsince=nowtick
end if
end if
if catholdrax<>0 then
catholdg=900
catholdw=200
catholdf=1
end if
end if
if macromode<>0 then
if millid<>0 or planmill<>0 or wood>=500 then
macroburstdone=1
end if
costg=unitcostgold(0)
costf=unitfood(0)
resgold=0
if millid=0 and planmill=0 and pendbldkind<>3 and wood+macrocarrywood>=450 then
resgold=buildcostgold(3)
end if
if raxcnt=0 and planraxcnt=0 and pendbldkind<>2 and nowtick>=1720 and farmcnt+planfarmcnt>=1 and resgold<buildcostgold(2)then
resgold=buildcostgold(2)
end if
if nowtick<3100 and peoncnt+peonqueued<15 and(freefood>=costf or foodcoming>=4 and foodcap+foodcoming>peoncnt+peonqueued)and hallcnt>0 and ownhalls(24)>=2 and spendgold-resgold>=costg then
id=ownhalls(0)
call prodslot(id)
key=subkey
k=trainingcount(id)
if(k=0 or k=1 and trainingticks(id)<=estdelay+4)and nowtick>=prodtbl(key+1)then
if canqueuetrain(id,0)<>0 then
res=queuetrain(id,0)
if probeissuetick<0 then
probeissuetick=nowtick
end if
prodtbl(key+1)=nowtick+6
peonqueued=peonqueued+1
call reservespend(costg,0,costf)
end if
end if
end if
placedok=0
if busysites<3 and nowtick>=nextbuildtick then
if millid=0 and planmill=0 and pendbldkind<>3 and spendwood>=buildcostwood(3)and spendgold>=buildcostgold(3)then
k=nearesttree(starthx,starthy)
if k>=0 then
call buildnearanchor(3,k mod mapdim,k\mapdim)
else
call buildnearanchor(3,starthx,starthy+6)
end if
end if
if millid<>0 or planmill<>0 then
tx=starthx-4*sidedir
ty=starthy-3
if millid<>0 then
tx=(starthx+millx)\2
ty=(starthy+milly)\2
end if
if placedok=0 and farmcnt+planfarmcnt=0 and pendbldkind<>1 and foodcap+foodcoming-(peoncnt+peonqueued)<=2 and spendgold>=buildcostgold(1)and spendwood>=buildcostwood(1)then
call buildnearanchor(1,starthx-4*sidedir,starthy-3)
end if
if placedok=0 and raxcnt=0 and planraxcnt=0 and pendbldkind<>2 and farmcnt+planfarmcnt>=1 and nowtick>=1800 and spendgold>=buildcostgold(2)and spendwood>=buildcostwood(2)then
call buildnearanchor(2,tx,ty)
end if
if placedok=0 and(raxcnt>0 or planraxcnt>0)and farmcnt+planfarmcnt<3 and pendbldkind<>1 and foodcap+foodcoming<22 and spendgold>=buildcostgold(1)and spendwood>=buildcostwood(1)and(foodcap+foodcoming-(peoncnt+peonqueued)<=1 or farmcnt+planfarmcnt=1 and nowtick>=2500 or farmcnt+planfarmcnt=2 and nowtick>=2950)then
call buildnearanchor(1,tx,ty)
end if
end if
end if
end if
if stallidx>=0 and(macromode<>0 or actmicro>4)then
tx=obsx(stallidx)
ty=obsy(stallidx)
call pickbuilder(tx,ty)
if builderid<>0 then
res=build(builderid,obssub(stallidx),tx,ty)
if macromode=0 then
actmicro=actmicro-1
end if
call setactorcd(builderid,estdelay+20)
end if
end if
if macromode=0 then
if pccnt>0 and peonlistcnt>0 then
j=0
ty=0
while j<peonlistcnt and ty<4 and actmicro>0
i=peonobs(j)
k=obsstate(i)
if k<>17 and k<>12 and k<>13 then
call cloudescape(obsx(i),obsy(i))
if subflag<>0 then
id=obsid(i)
key=id mod 512
aux1=131072+subx*256+suby
if obsidle(i)<>0 or ordtag(key)<>aux1 then
res=moveunit(id,subx,suby)
ordtag(key)=aux1
actmicro=actmicro-1
call setactorcd(id,18)
ty=ty+1
end if
end if
end if
j=j+1
wend
end if
if repairbld<>0 then
if tac(3468)<>0 then
zzrparg0=tac(3466)
zzrparg1=tac(3467)
if zzrparg1<=0 then
cnt=0
else
if zzrparg0<=0 then
cnt=1
else
cnt=(zzrparg0+7)\8
end if
end if
if hallcrisis<>0 and cnt<5 then
cnt=5
end if
if cnt>5 then
cnt=5
end if
else
cnt=1
end if
if repairercnt<cnt and(nowtick mod 4=1 or hallcrisis<>0)then
call pickbuilder(repairx,repairy)
if builderid<>0 then
call offerpath(builderid,4,repairbld,0,4,3400,36,0)
repairercnt=repairercnt+1
end if
end if
end if
if expscoutid<>0 then
i=obsindexof(expscoutid)
if i<0 or nowtick>expscoutuntil or homeencnt>=4 or hasnathall<>0 and hasouthall<>0 then
expscoutid=0
else
if tilevisible(expscoutx,expscouty)=0 then
call actorready(expscoutid)
if subflag<>0 and actmicro>4 then
if distance(obsx(i),obsy(i),expscoutx,expscouty)>4 then
res=moveunit(expscoutid,expscoutx,expscouty)
actmicro=actmicro-1
call setactorcd(expscoutid,36)
end if
end if
else
if hasnathall<>0 and distance(expscoutx,expscouty,nathx,nathy)<=6 or hasouthall<>0 and distance(expscoutx,expscouty,outhx,outhy)<=6 then
expscoutid=0
end if
end if
end if
end if
if expscoutid=0 and homeenstr<6 and actmicro>4 then
tx=0
ty=0
if hasnathall=0 and nataidx>=0 and(millid<>0 and armycnt>=2 or raxcnt=0 and spendwood>=800 and nowtick>=1600)then
if tilevisible(nathx,nathy)=0 then
tx=nathx
ty=nathy
end if
end if
if tx=0 and hasnathall<>0 and hasouthall=0 and outaidx>=0 and armycnt>=8 and not(plan=2 and(assaultcnt<14 or homeenstr>=6))and not(nowtick<tac(120)and(archcnt<6 or armycnt<14))then
if tilevisible(outhx,outhy)=0 then
tx=outhx
ty=outhy
end if
end if
if tx>0 then
call pickbuilder(tx,ty)
if builderid<>0 then
expscoutid=builderid
expscoutx=tx
expscouty=ty
expscoutuntil=nowtick+1200
res=moveunit(builderid,tx,ty)
actmicro=actmicro-1
call setactorcd(builderid,36)
end if
end if
end if
end if
if macromode<>0 then
if macroburstdone=0 then
cnt=1
if peoncnt>=6 then
cnt=2
end if
else
cnt=peoncnt-busysites-5
if cnt<1 then
cnt=1
end if
if cnt>7 then
cnt=7
end if
end if
if estwoodgath>=2500 then
cnt=0
else
if estgoldgath>=7800 then
cnt=peoncnt-2
end if
if estgoldgath>=8000 then
cnt=peoncnt
end if
end if
if cnt<0 then
cnt=0
end if
if cnt>peoncnt then
cnt=peoncnt
end if
else
aux1=spendgold-farmgold-rax1holdg-sol1holdg-catholdg
aux2=spendwood-farmwood-rax1holdw-catholdw
woodshortage=0
if halldonecnt>=2 and aux1>=1800 and(aux2<650 or farmneed>0 and aux2<850)or halldonecnt=1 and aux1>=1600 and aux2<450 then
woodshortage=1
end if
if woodpullbackactive=0 then
if aux2>1500 and aux1<1500 and woodshortage=0 then
woodpullbackactive=1
end if
else
if aux2<900 or aux1>=2000 or woodshortage<>0 then
woodpullbackactive=0
end if
end if
cnt=3
if raxcnt>0 then
cnt=5
if peoncnt>=11 and hallcnt<2 then
cnt=6
end if
end if
if hallcnt>=2 then
cnt=10
end if
if hallcnt>=3 then
cnt=13
end if
if hallcnt>=4 then
cnt=15
end if
if woodshortage<>0 then
cnt=cnt+10
else
if aux2<650 and aux1>=850 then
cnt=cnt+3
end if
end if
if woodpullbackactive<>0 then
if cnt>4 then
cnt=4
end if
end if
if cnt<2 then
cnt=2
end if
if cnt>26 then
cnt=26
end if
tac(3464)=cnt
end if
costg=3
if macromode<>0 then
costg=4
end if
if idlepeoncnt>0 and mainmineidx>=0 and minercnt<costg and nowtick<=120 and peonlistcnt>0 then
aux1=minex(mainmineidx)
aux2=miney(mainmineidx)
aux3=mineid(mainmineidx)
ty=0
while minercnt<costg and ty<costg
best=999999
bestid=0
j=0
while j<peonlistcnt
i=peonobs(j)
if obsidle(i)<>0 and obscarrying(i)=0 then
id=obsid(i)
if id<>expscoutid and plannedbuildkind(id)<0 then
call actorready(id)
if subflag<>0 then
dist=distance(obsx(i),obsy(i),aux1,aux2)
if dist<best then
best=dist
bestid=id
end if
end if
end if
end if
j=j+1
wend
if bestid<>0 then
res=harvest(bestid,aux3,0)
call setactorcd(bestid,estdelay+4)
minercnt=minercnt+1
mineminers(mainmineidx)=mineminers(mainmineidx)+1
ty=ty+1
else
ty=costg
end if
wend
end if
if macromode<>0 and peonlistcnt>0 then
flag=0
if millid=0 and planmill=0 and wood<500 and wood+macrocarrywood>=500 and gold>=450 then
flag=1
end if
if(millid<>0 or planmill<>0)and farmcnt+planfarmcnt=0 and peoncnt+peonqueued>=8 and wood<300 and wood+macrocarrywood>=300 then
flag=1
end if
if estwoodgath<2500 and estwoodgath+macrocarrywood>=2505 then
flag=1
end if
if flag<>0 then
j=0
while j<peonlistcnt
i=peonobs(j)
if obsmineassignment(i)=0 and obsstate(i)=9 then
id=obsid(i)
k=obsresource(i)
if k>=10 and k<100 and plannedbuildkind(id)<0 then
call actorready(id)
if subflag<>0 then
tx=nearestdropoff(obsx(i),obsy(i),1)
if tx=0 and hallcnt>0 then
tx=ownhalls(0)
end if
if tx<>0 then
res=deposit(id,tx)
call setactorcd(id,12)
chopmeta(id mod 512)=k
chopxy(id mod 512)=0
end if
end if
end if
end if
j=j+1
wend
end if
end if
if idlepeoncnt>0 and peonlistcnt>0 then
dval=6
if macromode=0 and obscount>480 then
dval=3
end if
j=0
ty=0
while j<peonlistcnt and ty<dval and(macromode<>0 or actmicro>4)
i=peonobs(j)
if obsidle(i)<>0 then
id=obsid(i)
if id<>expscoutid then
if plannedbuildkind(id)<0 then
call actorready(id)
if subflag<>0 then
ux=obsx(i)
uy=obsy(i)
flag=0
if obscarrying(i)<>0 then
k=nearestdropoff(ux,uy,1)
if k=0 and hallcnt>0 then
k=ownhalls(0)
end if
if k<>0 then
res=deposit(id,k)
flag=1
end if
end if
if flag=0 and macromode<>0 and macroburstdone<>0 and estgoldgath<7800 and mainmineidx>=0 and(lumbercnt>=1 or estwoodgath>=2500)then
if mineminers(mainmineidx)<5 then
res=harvest(id,mineid(mainmineidx),0)
minercnt=minercnt+1
mineminers(mainmineidx)=mineminers(mainmineidx)+1
flag=1
end if
end if
if flag=0 and lumbercnt<cnt then
aux1=1
if macromode=0 then
bestidx=3
if peoncnt>=7 then
bestidx=5
end if
if halldonecnt>=2 then
bestidx=12
end if
if halldonecnt>=3 then
bestidx=18
end if
if minercnt<bestidx then
aux1=0
end if
end if
if aux1<>0 then
k=-1
if macromode<>0 and millid<>0 or macromode=0 and milldone<>0 and distance(ux,uy,millx,milly)<=14 then
k=nearesttree(millx,milly)
end if
if k<0 then
k=nearesttree(ux,uy)
end if
if k>=0 then
res=harvest(id,k,1)
choptree(id mod 512)=k
chopmeta(id mod 512)=0
chopxy(id mod 512)=0
lumbercnt=lumbercnt+1
flag=1
end if
end if
end if
if flag=0 then
call pickbestmine(ux,uy)
if subbestid<>0 then
res=harvest(id,subbestid,0)
minercnt=minercnt+1
if subbestidx>=0 then
mineminers(subbestidx)=mineminers(subbestidx)+1
end if
flag=1
end if
end if
if flag=0 then
k=nearesttree(ux,uy)
if k>=0 then
res=harvest(id,k,1)
choptree(id mod 512)=k
chopmeta(id mod 512)=0
chopxy(id mod 512)=0
lumbercnt=lumbercnt+1
flag=1
end if
end if
if flag<>0 then
if macromode=0 then
actmicro=actmicro-1
end if
call setactorcd(id,estdelay+4)
ty=ty+1
end if
end if
end if
end if
end if
j=j+1
wend
end if
if peonlistcnt>0 and(macromode<>0 or woodpullbackactive=0 and spendwood<2200 and(obscount<=480 or nowtick mod 2=0))then
aux3=8
if macromode=0 then
aux3=3
if armycnt>=20 then
aux3=2
end if
if ownunits>110 then
aux3=1
end if
end if
j=0
bestidx=0
daux=0
while j<peonlistcnt and bestidx<aux3
i=peonobs(j)
if obsmineassignment(i)=0 then
costw=obsstate(i)
id=obsid(i)
dj=1
if macromode=0 and armycnt>=44 then
dj=0
if costw=9 and daux<12 then
daux=daux+1
dj=1
end if
end if
if dj<>0 and id<>expscoutid and costw<>12 and costw<>13 then
key=id mod 512
costg=obsresource(i)
ux=obsx(i)
uy=obsy(i)
tx=ux*256+uy
ty=chopmeta(key)\128
costf=chopmeta(key)mod 128
if costw=10 or costw=0 or ty=0 and costg<costf or ty>0 and(costg+5<costf or tx<>chopxy(key))then
chopmeta(key)=costg
chopxy(key)=0
else
if costw=9 and costg<100 then
if plannedbuildkind(id)<0 then
flag=0
if ty=0 then
if costg>costf and costg>0 then
flag=1
else
if estdelay>=4 then
chopmeta(key)=(nowtick+14)*128+costg
chopxy(key)=tx
end if
end if
else
if nowtick>=ty and costg>=costf then
flag=1
end if
end if
if flag<>0 then
bestid=-1
if macromode=0 and costg>0 and costg mod 20<>0 then
aux1=choptree(key)
if aux1>=0 then
aux2=aux1 mod mapdim-ux
if aux2<0 then
aux2=0-aux2
end if
dist=aux1\mapdim-uy
if dist<0 then
dist=0-dist
end if
if aux2<=1 and dist<=1 then
bestid=aux1
end if
end if
end if
if bestid<0 then
bestid=nearesttree(ux,uy)
choptree(key)=bestid
end if
flag=0
if bestid>=0 then
if tilevisible(bestid mod mapdim,bestid\mapdim)<>0 then
flag=1
end if
end if
if flag<>0 then
res=harvest(id,bestid,1)
aux2=costg+5
if ty=0 then
aux2=costg
end if
if aux2>100 then
aux2=100
end if
chopmeta(key)=(nowtick+18)*128+aux2
chopxy(key)=tx
bestidx=bestidx+1
else
chopmeta(key)=costg
chopxy(key)=0
end if
end if
end if
end if
end if
end if
end if
j=j+1
wend
end if
if macromode<>0 and peonlistcnt>0 then
if milldone<>0 and nowtick mod 16=11 then
j=0
while j<peonlistcnt
i=peonobs(j)
if obsmineassignment(i)=0 and obsstate(i)=8 and obscarrying(i)=0 then
id=obsid(i)
if plannedbuildkind(id)<0 then
call actorready(id)
if subflag<>0 then
if distance(obsx(i),obsy(i),millx,milly)>5 then
k=nearesttree(millx,milly)
if k>=0 then
res=harvest(id,k,1)
choptree(id mod 512)=k
chopmeta(id mod 512)=0
chopxy(id mod 512)=0
call setactorcd(id,24)
end if
end if
end if
end if
end if
j=j+1
wend
end if
if nowtick mod 8=3 then
tx=0
while tx<peonlistcnt
i=peonobs(tx)
if obscarrying(i)=0 then
id=obsid(i)
k=obsstate(i)
if k<>12 and k<>13 then
if plannedbuildkind(id)<0 then
aux1=obsmineassignment(i)
flag=0
if aux1=0 and(macroburstdone<>0 and estgoldgath<7800 and mainmineidx>=0 and lumbercnt>1 or estwoodgath>=2500 and lumbercnt>0)then
if estwoodgath>=2500 or mineminers(mainmineidx)<5 then
call actorready(id)
if subflag<>0 then
call pickbestmine(starthx,starthy)
if subbestid<>0 then
res=harvest(id,subbestid,0)
call setactorcd(id,14)
if subbestidx>=0 then
mineminers(subbestidx)=mineminers(subbestidx)+1
end if
lumbercnt=lumbercnt-1
flag=1
end if
end if
end if
end if
if flag=0 and aux1<>0 and estgoldgath>=7800 and lumbercnt<cnt then
call actorready(id)
if subflag<>0 then
k=nearesttree(obsx(i),obsy(i))
if millid<>0 then
k=nearesttree(millx,milly)
end if
if k>=0 then
res=harvest(id,k,1)
actmicro=actmicro-1
choptree(id mod 512)=k
chopmeta(id mod 512)=0
chopxy(id mod 512)=0
call setactorcd(id,16)
lumbercnt=lumbercnt+1
end if
end if
end if
end if
end if
end if
tx=tx+1
wend
end if
end if
if macromode=0 then
if nowtick>=nextrebaltick and(nowtick mod 48=7 or nowtick mod 48=31)and peonlistcnt>0 and obscount<=480 then
nextrebaltick=nowtick+20
di=totalminecap
if di<5*halldonecnt then
di=5*halldonecnt
end if
if di<5 then
di=5
end if
tac(3462)=di
daux=400
if farmneed>=2 then
daux=550
end if
tac(3463)=daux
ty=0
drow=0
if woodpullbackactive=0 then
if woodshortage<>0 and minercnt>3+3*halldonecnt then
drow=2
else
if lumbercnt<cnt and spendwood<daux and minercnt>di then
drow=1
end if
end if
end if
if drow>0 then
tx=0
while tx<peonlistcnt and ty<drow and actmicro>3
i=peonobs(tx)
if obscarrying(i)=0 and obsmineassignment(i)<>0 then
id=obsid(i)
k=obsstate(i)
if id<>expscoutid and k<>12 and k<>13 and k<>15 and k<>16 and k<>17 then
if plannedbuildkind(id)<0 then
call actorready(id)
if subflag<>0 then
k=nearesttree(obsx(i),obsy(i))
if k>=0 then
res=harvest(id,k,1)
actmicro=actmicro-1
choptree(id mod 512)=k
chopmeta(id mod 512)=0
chopxy(id mod 512)=0
call setactorcd(id,96)
lumbercnt=lumbercnt+1
minercnt=minercnt-1
ty=ty+1
end if
end if
end if
end if
end if
tx=tx+1
wend
end if
if ty=0 and woodshortage=0 then
dk=3
if woodpullbackactive<>0 then
dk=2
end if
bestidx=-1
j=0
while j<minecnt and bestidx<0
if mineok(j)<>0 and mineminers(j)<5 then
bestidx=j
end if
j=j+1
wend
tx=0
while tx<peonlistcnt and ty<dk and actmicro>4 and bestidx>=0
i=peonobs(tx)
if obscarrying(i)=0 then
id=obsid(i)
k=obsstate(i)
if id<>expscoutid and k<>12 and k<>13 and k<>15 and k<>16 and k<>17 then
if plannedbuildkind(id)<0 then
call actorready(id)
if subflag<>0 then
flag=0
aux1=obsmineassignment(i)
if aux1=0 and lumbercnt>cnt and(woodpullbackactive<>0 or spendwood>=350)then
flag=1
end if
if aux1<>0 and woodpullbackactive=0 and aux1<>mineid(bestidx)then
aux2=aux1 mod 64
if minehid(aux2)=aux1 then
aux3=minehidx(aux2)
if aux3>=0 then
if mineminers(aux3)>5 then
flag=1
end if
end if
end if
end if
if flag<>0 then
res=harvest(id,mineid(bestidx),0)
actmicro=actmicro-1
call setactorcd(id,96)
mineminers(bestidx)=mineminers(bestidx)+1
if aux1=0 then
lumbercnt=lumbercnt-1
choptree(id mod 512)=-1
chopmeta(id mod 512)=0
chopxy(id mod 512)=0
end if
ty=ty+1
if mineminers(bestidx)>=5 then
bestidx=-1
j=0
while j<minecnt and bestidx<0
if mineok(j)<>0 and mineminers(j)<5 then
bestidx=j
end if
j=j+1
wend
end if
end if
end if
end if
end if
end if
tx=tx+1
wend
end if
end if
if nowtick>=144 and nowtick mod 48=0 and hallcnt>0 and obscount<=450 then
i=0
while i<hallcnt
id=ownhalls(i)
ux=ownhalls(12+i)\256
uy=ownhalls(12+i)mod 256
bestidx=-1
best=999999
j=0
while j<minecnt
if minegold(j)>0 then
dist=distance(ux,uy,minex(j),miney(j))
if dist<=14 then
daux=dist
if mineminers(j)>=5 then
daux=daux+40
end if
if daux<best then
best=daux
bestidx=j
end if
end if
end if
j=j+1
wend
flag=0
tx=0
ty=0
daux=0
if bestidx<0 then
daux=1
else
if mineminers(bestidx)>=5 then
daux=1
end if
end if
if halldonecnt=1 and minercnt>=5 or woodshortage<>0 then
daux=1
end if
if peoncnt=5 and minercnt>=3 then
daux=1
end if
if woodpullbackactive=0 and lumbercnt<cnt and daux<>0 then
di=ux+1
if sidedir<0 then
di=ux+2
end if
k=nearesttree(di,uy+1)
if k>=0 then
flag=2
tx=k mod mapdim
ty=k\mapdim
end if
end if
if flag=0 and bestidx>=0 then
flag=1
tx=minex(bestidx)
ty=miney(bestidx)
end if
if flag=0 then
di=ux+1
if sidedir<0 then
di=ux+2
end if
k=nearesttree(di,uy+1)
if k>=0 then
flag=2
tx=k mod mapdim
ty=k\mapdim
end if
end if
if flag<>0 then
dval=flag*65536+tx*256+ty
call prodslot(id)
if subkey>=0 then
if prodtbl(subkey+2)<>dval then
res=setrally(id,tx,ty)
prodtbl(subkey+2)=dval
end if
end if
end if
i=i+1
wend
end if
end if
if macromode=0 then
if unarmedtwr<>0 and millalmost<>0 then
costg=towerupgradegold(1)
costw=towerupgradewood(1)
call prodslot(unarmedtwr)
key=subkey
if nowtick>=prodtbl(key+1)and nowtick>=prodtbl(key+10)and spendgold-farmgold>=costg and spendwood-farmwood>=costw then
if canqueueupgradetower(unarmedtwr,1)<>0 then
res=queueupgradetower(unarmedtwr,1)
prodtbl(key+1)=nowtick+estdelay+5
prodtbl(key+10)=nowtick+estdelay+5
call reservespend(costg,costw,0)
end if
end if
end if
tac(3478)=0
if farmneed>0 and hallcnt>0 then
dval=1
if farmneed>=2 and raxdonecnt>=3 and halldonecnt>=2 and ownunits<=130 and obscount<=480 then
dval=2
end if
i=0
while i<dval and farmneed>0 and spendgold-rax1holdg-sol1holdg>=500 and spendwood-rax1holdw>=300
call buildfarmreserved()
if placedok<>0 then
tac(3478)=1
farmneed=farmneed-1
farmgold=farmgold-500
if farmgold<0 then
farmgold=0
end if
farmwood=farmwood-300
if farmwood<0 then
farmwood=0
end if
else
i=dval
end if
i=i+1
wend
end if
if farmdonecnt=0 and hallcnt<=1 and peoncnt+peonqueued<9 then
i=0
while i<hallcnt
id=ownhalls(i)
if ownhalls(24+i)>=2 and peoncnt+peonqueued<9 and freefood-sol1holdf>=1 then
tx=resgold
ty=reswood
costg=farmgold
resgold=rax1holdg+sol1holdg
if peoncnt+peonqueued<9 then
farmgold=0
end if
call trytrainunit(id,0)
resgold=tx
reswood=ty
farmgold=costg
if subflag<>0 then
peonqueued=peonqueued+1
end if
end if
i=i+1
wend
end if
if catholdrax<>0 and catprioack<2 then
tx=resgold
ty=reswood
resgold=0
reswood=0
call trytrainunit(catholdrax,5)
resgold=tx
reswood=ty
if subflag<>0 then
catqueued=catqueued+1
armycnt=armycnt+1
catholdg=0
catholdw=0
catholdf=0
end if
end if
if solomode<>0 then
cnt=peontargetnow
if farmdonecnt=0 and hallcnt<=1 and cnt>9 then
cnt=9
end if
i=0
while i<hallcnt
id=ownhalls(i)
aux2=ownhalls(24+i)
if peoncnt+peonqueued<cnt and freefood-sol1holdf-catholdf>=1 and not(homeencnt>=3 and armycnt<6 and peoncnt>=6)and not(solofund<>0 and peoncnt+peonqueued>=12 and spendgold-farmgold-catholdg<1200)then
flag=1
if defgold>0 and(peoncnt+peonqueued>=12 and halldonecnt<=1 or(homeenstr>0 or proxyid<>0 or homeemerg<>0)and peoncnt+peonqueued>=10 and homedefstr<defneedstr)and(spendgold-farmgold-defgold-catholdg<400 or freefood-deffood-catholdf<1)then
flag=0
end if
if flag<>0 and(aux2>=2 or aux2=1 and homeemerg=0 and spendgold-farmgold-catholdg>=800)then
tx=resgold
ty=reswood
resgold=rax1holdg+sol1holdg+catholdg
reswood=rax1holdw+catholdw
call trytrainunit(id,0)
resgold=tx
reswood=ty
if subflag<>0 then
peonqueued=peonqueued+1
end if
end if
end if
i=i+1
wend
end if
tx=6
ty=12
costf=3000
bestidx=1
aux1=0
if seatrole=1 or h2a1=0 and nowtick>=1200 or nathalldone<>0 and raxcnt>=3 or openingmode=1 and tx>=4 then
aux1=1
end if
aux2=0
if seatrole=1 or h2a1=0 and nowtick>=1200 then
aux2=1
end if
if churchalmost<>0 then
bestid=churchid
if church2done<>0 then
if researchkind(churchid)>=0 or trainingcount(churchid)>0 then
if researchkind(church2id)<0 then
if trainingcount(church2id)=0 then
bestid=church2id
end if
end if
end if
end if
if tx>0 and aux1<>0 and plan<>1 and homeemerg=0 and nowtick>=costf and(openingmode=1 or nathalldone<>0 and researchlevel(4)>0)then
if researchlevel(8)=0 then
cnt=-1
if openingmode=1 and seatrole=1 and homeenstr<6 and solofund=0 or 0 or nowtick>=13500 and hasouthall<>0 and armycnt>=24 and clericcnt>=4 and homeenstr<6 and solofund=0 and catholdg=0 and(seatrole=1 or church2done<>0)then
cnt=1100
end if
if cnt>=0 or spendgold>=1500 then
call tryresearch(bestid,8,1500,cnt)
end if
end if
end if
bestid=churchid
if church2done<>0 then
if researchkind(churchid)>=0 or trainingcount(churchid)>0 then
if researchkind(church2id)<0 then
if trainingcount(church2id)=0 then
bestid=church2id
end if
end if
end if
end if
if-1 then
if researchlevel(6)=0 and clericcnt+clericqueued>=1 then
call tryresearch(bestid,6,750,350)
end if
if churchdone<>0 and researchlevel(6)>0 then
if researchlevel(4)=0 and clericcnt+clericqueued>=2 and plan<>1 then
call tryresearch(bestid,4,750,450)
end if
if researchlevel(4)>0 and researchlevel(5)=0 and(sweepmode<>0 or 0 or nowtick>=9600 and clericcnt>=3 and spendgold>=1800)then
call tryresearch(bestid,5,1500,-1)
end if
if nowtick>=17280 and researchlevel(7)=0 and researchlevel(8)>0 and magecnt>=4 and tac(115)>=28 and foodused>=120 and farmgold=0 and homeemerg=0 and catholdg=0 and spendgold>=6800 then
call tryresearch(bestid,7,6000,-1)
end if
if nowtick>=18720 and researchlevel(9)=0 and researchlevel(8)>0 and objstalled>=720 and magecnt>=4 and farmgold=0 and homeemerg=0 and catholdg=0 and spendgold>=8800 then
call tryresearch(bestid,9,8000,-1)
end if
end if
end if
end if
if millalmost<>0 and(archcnt>=2 or hasnathall<>0 or plan=4 or nowtick<tac(120))and solofund=0 then
if researchlevel(0)=0 then
call tryresearch(millid,0,750,400)
end if
if milldone<>0 and researchlevel(0)=1 and plan<>1 and(archcnt>=5 or plan=4 or nowtick<tac(120))and(hasnathall<>0 or plan=4 or nowtick<tac(120))then
call tryresearch(millid,0,1500,950)
end if
end if
cnt=6
if smithalmost<>0 and(armycnt>=4 or openingmode=2)and solofund=0 and not(nowtick<tac(120)and researchlevel(0)=0)then
flag=0
if(soldcnt>=cnt or nowtick<tac(120))and plan<>1 and plan<>2 and plan<>4 then
flag=1
end if
if flag<>0 then
if researchlevel(1)=0 then
call tryresearch(smithid,1,750,450)
end if
if smithdone<>0 and researchlevel(1)=1 then
call tryresearch(smithid,1,1500,950)
end if
if smithdone<>0 and researchlevel(1)>=2 then
if researchlevel(2)=0 then
call tryresearch(smithid,2,750,450)
end if
if researchlevel(2)=1 and hasnathall<>0 then
call tryresearch(smithid,2,1500,1000)
end if
end if
else
if researchlevel(2)=0 then
call tryresearch(smithid,2,750,450)
end if
if smithdone<>0 and researchlevel(2)>=1 then
if researchlevel(1)=0 then
call tryresearch(smithid,1,750,450)
end if
if researchlevel(1)=1 and hasnathall<>0 and plan<>1 then
call tryresearch(smithid,1,1500,1000)
end if
if researchlevel(2)=1 and(researchlevel(1)>=2 or plan=2)and hasnathall<>0 and plan<>1 then
call tryresearch(smithid,2,1500,1000)
end if
end if
end if
end if
if stablesalmost<>0 and knightswing<>0 and solofund=0 and(stablesdone=0 or knightcnt+knightqueued>=1 or openingmode=2)then
if researchlevel(3)=0 then
call tryresearch(stablesid,3,750,500)
end if
if stablesdone<>0 and researchlevel(3)=1 and plan<>1 and(knightcnt+knightqueued>=2 or openingmode=2)then
call tryresearch(stablesid,3,1500,1000)
end if
end if
wantkind=-1
wantax=starthx+4*sidedir
wantay=starthy
costg=3
costw=0
k=2
dist=9600
if hallcnt=0 and planhallcnt=0 then
wantkind=0
wantax=starthx
wantay=starthy
end if
if wantkind<0 and raxcnt+planraxcnt=0 and peoncnt>=6 and busysites<2 and(nowtick>=costw or homeenstr>=2 or proxyid<>0 or homeemerg<>0)then
wantkind=2
zzrparg0=starthx
zzrparg1=4
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy+6
end if
if wantkind<0 and openingmode=1 and(seatrole=1 or solomode<>0 and tx>=4)and raxcnt>=1 and homeemerg=0 and homeenstr<4 and busysites<3 then
if churchcnt+planchurch=0 then
if canbuild(6)<>0 then
wantkind=6
zzrparg0=starthx
zzrparg1=-2
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy-6
end if
end if
if wantkind<0 and k>=2 and churchcnt+planchurch<2 and nowtick>=dist and(tx>0 or ty>=10)then
if canbuild(6)<>0 then
wantkind=6
zzrparg0=starthx
zzrparg1=-2
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy+6
end if
end if
end if
if wantkind<0 and openingmode=2 and raxcnt>=1 and homeemerg=0 and busysites<3 then
if smithid=0 and plansmith=0 and peoncnt>=8 then
if canbuild(7)<>0 then
wantkind=7
zzrparg0=starthx
zzrparg1=-2
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy+6
end if
end if
if wantkind<0 and knightswing<>0 and smithdone<>0 and stablesid=0 and planstables=0 then
if canbuild(5)<>0 then
wantkind=5
zzrparg0=starthx
zzrparg1=5
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy+7
end if
end if
end if
if wantkind<0 and tac(115)>=4 and busysites<3 and(nowtick<tac(120)or nowtick<tac(121)or tac(4078)=4)then
if millid=0 and planmill=0 and raxcnt>0 then
wantkind=3
di=starthx+1
if sidedir<0 then
di=starthx+2
end if
j=nearesttree(di,starthy+1)
if j>=0 then
wantax=j mod mapdim
wantay=j\mapdim
else
wantax=starthx
wantay=starthy+6
end if
else
if milldone<>0 and smithid=0 and plansmith=0 and tac(4062)<2 and nowtick>=tac(4061)then
if canbuild(7)<>0 then
wantkind=7
zzrparg0=starthx
zzrparg1=-2
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy+6
tac(4061)=nowtick+144
tac(4062)=tac(4062)+1
end if
end if
end if
end if
if wantkind<0 and tac(4078)=3 and milldone<>0 and hasnathall<>0 and armycnt>=6 and churchcnt+planchurch=0 and homeemerg=0 and busysites<3 then
if canbuild(6)<>0 then
wantkind=6
zzrparg0=starthx
zzrparg1=-2
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy-6
end if
end if
if tac(4078)=5 and costg<6 then
costg=6
end if
if wantkind<0 and milldone<>0 and smithid=0 and plansmith=0 and nowtick>=5760 and tac(115)>=6 and(plan=5 or entwrcnt>0 or nowtick<tac(121))and busysites<3 then
if canbuild(7)<>0 then
wantkind=7
zzrparg0=starthx
zzrparg1=-2
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy+6
end if
end if
flag=0
if solomode<>0 then
if soldcnt+soldqueued>=3 or nowtick>=3000 and(nowtick<tac(120)or nowtick<tac(121)or plan=4 or plan=5)or nowtick>=3600 then
flag=1
end if
else
if nowtick>=4200 and soldcnt+soldqueued>=7 or nowtick>=4800 or nowtick>=3000 and(nowtick<tac(120)or nowtick<tac(121)or plan=4 or plan=5)then
flag=1
end if
end if
if wantkind<0 and flag<>0 and millid=0 and planmill=0 and(raxcnt>0 or hasnathall<>0)and busysites<2 then
wantkind=3
di=starthx+1
if sidedir<0 then
di=starthx+2
end if
j=nearesttree(di,starthy+1)
if j>=0 then
wantax=j mod mapdim
wantay=j\mapdim
else
wantax=starthx
wantay=starthy+6
end if
end if
if wantkind<0 and millid<>0 and twrcnt+plantwrcnt<2 and busysites<3 and(twrcnt+plantwrcnt=0 and(homeenstr>=6 or proxyid<>0 or homeemerg<>0)or twrcnt+plantwrcnt=1 and(hasnathall<>0 or homeemerg<>0)and(homeenstr>=14 or homeemerg<>0 and worstbasedef>=6))then
wantkind=4
if worstbaseidx>=0 then
j=bases(worstbaseidx*16+1)
zzrparg0=j\256
zzrparg1=7
zzrparg2=2
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=j mod 256
else
zzrparg0=starthx
zzrparg1=8
zzrparg2=2
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy
end if
end if
if wantkind<0 and hasnathall=0 and planhallcnt=0 and nataidx>=0 and millid<>0 and raxcnt>=1 and proxyid=0 and homeemerg=0 and busysites<3 and(homeenstr<4 and(armycnt>=costg or nowtick>=3200)or homeenstr<10 and armycnt>=8 and(twrcnt>=1 or raxcnt>=2 or nowtick>=5400)or spendgold>=1500 and spendwood>=950 and armycnt>=5 or solomode<>0 and seatrole=1 and nowtick>=5400 and homeenstr<12 and spendgold>=1200 and spendwood>=800 or raxcnt>=2 and homeenstr<6 and(armycnt>=costg+2 or nowtick>=4000))then
wantkind=0
wantax=nathx
wantay=nathy
end if
if wantkind<0 and seatrole=1 and milldone<>0 and(homeemerg=0 and homeenstr<4 or solomode<>0 and hasnathall<>0 and armycnt>=6 and spendgold>=1000 and spendwood>=500)and busysites<3 and(hasnathall<>0 or nowtick>=3800 and armycnt>=6)then
if churchcnt+planchurch=0 then
if canbuild(6)<>0 then
wantkind=6
zzrparg0=starthx
zzrparg1=-2
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy-6
end if
end if
if wantkind<0 and seatrole=1 and k>=2 and churchcnt+planchurch<2 and nowtick>=dist and tx>0 and raxcnt>=3 and nathalldone<>0 and clericcnt>=4 and armycnt>=16 then
if canbuild(6)<>0 then
wantkind=6
zzrparg0=starthx
zzrparg1=-2
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy+6
end if
end if
end if
if wantkind<0 and raxcnt+planraxcnt<2 and busysites<3 and(hasnathall<>0 or planhallcnt>0 or homeenstr>=4 or proxyid<>0 or millid<>0 and nowtick>=4000)then
wantkind=2
zzrparg0=starthx
zzrparg1=7
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy-5
end if
if wantkind<0 and solofund<>0 then
wantkind=6
zzrparg0=starthx
zzrparg1=-2
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy-6
end if
if wantkind<0 and milldone<>0 and smithid=0 and plansmith=0 and raxdonecnt>=1 and(hasnathall<>0 or armycnt>=7 or plan=5 or nowtick<tac(120)and archcnt>=3)and busysites<3 then
if canbuild(7)<>0 then
wantkind=7
zzrparg0=starthx
zzrparg1=-2
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy+6
end if
end if
if wantkind<0 and raxcnt+planraxcnt<3 and busysites<3 and(nathalldone<>0 or hasnathall<>0 and spendgold>=1300 and spendwood>=550)then
wantkind=2
zzrparg0=nathx
zzrparg1=4
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=nathy+5
end if
flag=0
if plan=1 or plan=2 and(assaultcnt<14 or homeenstr>=6)or nowtick<tac(120)and(archcnt<6 or armycnt<14)then
flag=1
end if
if wantkind<0 and flag=0 and nathalldone<>0 and hasouthall=0 and planhallcnt=0 and outaidx>=0 and armycnt>=10 and raxcnt>=2 and homeenstr<6 and homeemerg=0 and busysites<3 then
wantkind=0
wantax=outhx
wantay=outhy
end if
if wantkind<0 and milldone<>0 and homeemerg=0 and busysites<3 then
if canbuild(6)<>0 then
if churchcnt+planchurch=0 and(hasouthall<>0 and raxcnt>=3 and smithid<>0 or nathalldone<>0 and raxcnt>=3 and nowtick>=9600 or nowtick>=7200 and clcnt=0 and raxcnt>=2)then
wantkind=6
zzrparg0=starthx
zzrparg1=-2
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy-6
end if
if wantkind<0 and k>=2 and churchcnt+planchurch<2 and nowtick>=dist and nathalldone<>0 and hasouthall<>0 and raxcnt>=3 and clericcnt>=4 and armycnt>=16 and homeenstr<6 then
wantkind=6
zzrparg0=starthx
zzrparg1=-2
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy+6
end if
end if
end if
if wantkind<0 and raxcnt+planraxcnt<4 and busysites<3 and nathalldone<>0 and(hasouthall<>0 or spendgold>=1600 and spendwood>=1500)then
wantkind=2
zzrparg0=nathx
zzrparg1=4
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=nathy+5
end if
if wantkind<0 and knightswing<>0 and plan<>5 and stablesid=0 and planstables=0 and smithdone<>0 and(hasnathall<>0 or openingmode=2)and raxcnt>=2 and homeemerg=0 and busysites<3 then
if canbuild(5)<>0 then
wantkind=5
zzrparg0=starthx
zzrparg1=5
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=starthy+7
end if
end if
if wantkind<0 and not(plan=2 and assaultcnt<22)and outhalldone<>0 and hallcnt<4 and planhallcnt=0 and armycnt>=18 and homeemerg=0 and homeenstr=0 and spendgold>=1400 and spendwood>=850 and busysites<3 then
best=999999
bestid=-1
j=0
while j<minecnt
if mineok(j)=0 and minegold(j)>=15000 then
dist=distance(starthx,starthy,minex(j),miney(j))
if dist<=92 and dist<best then
best=dist
bestid=j
end if
end if
j=j+1
wend
if bestid>=0 then
wantkind=0
wantax=minex(bestid)-4*sidedir
wantay=miney(bestid)
end if
end if
if wantkind<0 and nathalldone<>0 and busysites<3 then
cnt=6
if spendgold>=1800 and freefood+foodcoming>=5 then
cnt=8
end if
if spendgold>=3000 and spendwood>=1000 and freefood+foodcoming>=8 then
cnt=9
end if
if raxcnt+planraxcnt<cnt and spendgold>=1100 then
wantkind=2
zzrparg0=nathx
zzrparg1=5
zzrparg2=3
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
wantax=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
wantax=-1
else
wantax=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
wantax=zzrparg0-zzrparg1+4-zzrparg2
else
wantax=-1
end if
end if
end if
wantay=nathy-5
end if
end if
if wantkind>=0 then
if wantkind=0 then
if(hasnathall=0 or hasouthall=0 and flag=0 or spendwood>=900)and(homeenstr<6 or hasnathall=0 and homeenstr<12 and armycnt>=6)and homeemerg=0 and(armycnt>=3 or costg=0)then
costw=buildcostwood(0)
if reswood<costw then
reswood=costw
end if
if spendwood>=750 and resgold<buildcostgold(0)then
resgold=buildcostgold(0)
end if
end if
else
if wantkind<>2 or raxcnt<3 then
costg=buildcostgold(wantkind)
costw=buildcostwood(wantkind)
if resgold<costg then
resgold=costg
end if
if reswood<costw then
reswood=costw
end if
end if
end if
if tac(3478)=0 or obscount<=480 then
call buildnearanchor(wantkind,wantax,wantay)
else
placedok=0
end if
if placedok<>0 then
if wantkind=6 then
solofund=0
if resgold>=800 then
resgold=0
end if
if reswood>=500 then
reswood=0
end if
end if
end if
end if
i=0
while i<2
id=churchid
aux3=churchalmost
k=churchdone
if i=1 then
id=church2id
aux3=church2almost
k=church2done
end if
if id<>0 and aux3<>0 and freefood-catholdf>=1 then
if researchkind(id)<0 then
if queuedresearchcount(id)=0 then
flag=0
if clericcnt+clericqueued<bestidx and clericcnt+clericqueued=0 then
costg=resgold
if wantkind<>1 and homeenstr=0 and proxyid=0 then
resgold=catholdg
else
if resgold<catholdg then
resgold=catholdg
end if
end if
call trytrainunit(id,6)
resgold=costg
if subflag<>0 then
clericqueued=clericqueued+1
flag=1
end if
end if
if flag=0 and k<>0 and tx>0 and aux1<>0 and plan<>1 and homeemerg=0 and clericcnt+clericqueued>=bestidx and(openingmode=1 or nathalldone<>0 and researchlevel(4)>0 and clericcnt>=2 and(researchlevel(8)>0 or spendgold-catholdg>=1500))then
cnt=tx
if researchlevel(8)=0 and openingmode<>1 and-1 and cnt>1 then
cnt=1
end if
if magecnt+magequeued<cnt then
costg=resgold
if(openingmode=1 or researchlevel(8)>0)and wantkind<>1 and homeenstr=0 then
resgold=catholdg
else
if resgold<catholdg then
resgold=catholdg
end if
end if
call trytrainunit(id,3)
resgold=costg
if subflag<>0 then
magequeued=magequeued+1
flag=1
else
if researchlevel(8)>0 and nowtick>=13500 and armycnt>=20 and magecnt+magequeued<2 and trainingcount(id)=0 and homeenstr=0 and proxyid=0 and catholdg=0 and resgold<900 then
resgold=900
end if
end if
end if
end if
if flag=0 and k<>0 and-1 and(researchlevel(6)>0 or clericcnt+clericqueued<2 or clericcnt+clericqueued<bestidx)then
cnt=ty
if researchlevel(4)=0 and cnt>4 then
cnt=4
end if
if clericcnt+clericqueued<cnt then
costg=resgold
if wantkind<>1 and homeenstr=0 and proxyid=0 then
resgold=catholdg
else
if resgold<catholdg then
resgold=catholdg
end if
end if
call trytrainunit(id,6)
resgold=costg
if subflag<>0 then
clericqueued=clericqueued+1
flag=1
else
if trainingcount(id)=0 and homeenstr=0 and proxyid=0 and catholdg=0 and resgold<700 then
resgold=700
end if
end if
end if
end if
end if
end if
end if
i=i+1
wend
if defgold>0 and solofund=0 and catholdg=0 and not(wantkind=0 and hasnathall=0 and spendwood>=800 and homeemerg=0 and(armycnt>=8 or nowtick>=5400 and armycnt>=6))then
resgold=0
reswood=0
end if
if resgold<catholdg then
resgold=catholdg
end if
if reswood<catholdw then
reswood=catholdw
end if
costg=65
if tac(4078)=2 and soldcnt+soldqueued<4 then
costg=0
end if
if plan=1 then
if costg>55 then
costg=55
end if
else
if plan=4 then
costg=costg+10
if costg>85 then
costg=85
end if
end if
end if
costw=5
if costw>0 then
if plan=1 then
if assaultcnt<10 then
costw=0
else
if costw>2 then
costw=2
end if
end if
else
if plan<>5 and entwrcnt<2 then
k=2+assaultcnt\6
if k<costw then
costw=k
end if
end if
end if
end if
costf=4
best=24
bestidx=0
if soldcnt+archcnt>=best and(best<24 or openingmode<>0)and nowtick<14400 and homeemerg=0 and homeenstr=0 then
if churchdone<>0 and tx>0 and magecnt+magequeued<tx or churchdone<>0 and clericcnt+clericqueued<ty or stablesdone<>0 and knightswing<>0 and knightcnt+knightqueued<costf or smithdone<>0 and catcnt+catqueued<costw then
bestidx=1
end if
end if
ux=stagex
uy=stagey
flag=0
if homeemerg<>0 and homeenx>0 then
ux=homeenx
uy=homeeny
flag=1
end if
if flag=0 then
if opphase=1 or opphase=2 then
ux=oprvx
uy=oprvy
end if
if opphase>=3 and formx>0 then
ux=formx
uy=formy
end if
end if
if ux<4 then
ux=4
end if
if ux>mapdim-4 then
ux=mapdim-4
end if
if uy<4 then
uy=4
end if
if uy>mapdim-4 then
uy=mapdim-4
end if
i=0
while i<raxcnt
id=ownbarracks(i)
aux3=ownbarracks(16+i)
call prodslot(id)
key=subkey
aux1=prodtbl(key+2)
if aux1=0 or distance(aux1\256,aux1 mod 256,ux,uy)>8 then
res=setattackrally(id,ux,uy)
prodtbl(key+2)=ux*256+uy
end if
aux2=0
if aux3>=2 then
aux2=1
else
if aux3=1 then
if trainingcount(id)=0 then
aux2=1
end if
end if
end if
if aux2<>0 then
flag=0
daux=3
if soldcnt+soldqueued=0 and sol1holdg>0 then
tx=resgold
ty=farmgold
resgold=0
farmgold=0
call trytrainunit(id,1)
resgold=tx
farmgold=ty
if subflag<>0 then
soldqueued=soldqueued+1
armycnt=armycnt+1
sol1holdg=0
sol1holdf=0
flag=1
end if
end if
if flag=0 and soldcnt+soldqueued<daux and armycnt<daux then
tx=resgold
resgold=0
call trytrainunit(id,1)
resgold=tx
if subflag<>0 then
soldqueued=soldqueued+1
armycnt=armycnt+1
flag=1
end if
end if
if catholdrax<>0 and id=catholdrax then
flag=1
end if
if flag=0 and smithdone<>0 and costw>0 and(armycnt>=6 or openingmode=2 or nowtick<tac(120))and catcnt+catqueued<costw and freefood-catholdf>=1 then
if spendwood-farmwood-catholdw>=unitcostwood(5)then
call trytrainunit(id,5)
if subflag<>0 then
catqueued=catqueued+1
armycnt=armycnt+1
flag=1
end if
end if
end if
if flag=0 and stablesdone<>0 and knightswing<>0 and knightcnt+knightqueued<costf and freefood-catholdf>=1 then
call trytrainunit(id,4)
if subflag<>0 then
knightqueued=knightqueued+1
armycnt=armycnt+1
flag=1
end if
end if
if flag=0 and freefood-catholdf>=1 and(bestidx=0 or spendgold-catholdg>=1600)then
if milldone<>0 and(hasnathall<>0 or nowtick<tac(120))and(soldcnt+soldqueued>=3 or nowtick<tac(120))then
if(archcnt+archqueued)*100<(soldcnt+soldqueued+archcnt+archqueued+1)*costg then
daux=reswood
dval=resgold
if hasnathall<>0 or nowtick<tac(120)then
reswood=catholdw
end if
if solomode<>0 and archcnt<6 and(nowtick<tac(120)or nowtick<tac(121))then
resgold=catholdg
end if
call trytrainunit(id,2)
reswood=daux
resgold=dval
if subflag<>0 then
archqueued=archqueued+1
armycnt=armycnt+1
flag=1
end if
end if
end if
if flag=0 and not(nowtick<tac(120)and milldone<>0 and soldcnt>=10 and archcnt*2<soldcnt and spendgold<1100)then
call trytrainunit(id,1)
if subflag<>0 then
soldqueued=soldqueued+1
armycnt=armycnt+1
flag=1
end if
end if
end if
end if
i=i+1
wend
if solomode=0 then
cnt=peontargetnow
if farmdonecnt=0 and hallcnt<=1 and cnt>9 then
cnt=9
end if
i=0
while i<hallcnt
id=ownhalls(i)
aux2=ownhalls(24+i)
if peoncnt+peonqueued<cnt and freefood-sol1holdf-catholdf>=1 and not(homeencnt>=3 and armycnt<6 and peoncnt>=6)and not(solofund<>0 and peoncnt+peonqueued>=12 and spendgold-farmgold-catholdg<1200)then
flag=1
if defgold>0 and(peoncnt+peonqueued>=12 and halldonecnt<=1 or(homeenstr>0 or proxyid<>0 or homeemerg<>0)and peoncnt+peonqueued>=10 and homedefstr<defneedstr)and(spendgold-farmgold-defgold-catholdg<400 or freefood-deffood-catholdf<1)then
flag=0
end if
if flag<>0 and(aux2>=2 or aux2=1 and homeemerg=0 and spendgold-farmgold-catholdg>=800)then
tx=resgold
ty=reswood
resgold=rax1holdg+sol1holdg+catholdg
reswood=rax1holdw+catholdw
call trytrainunit(id,0)
resgold=tx
reswood=ty
if subflag<>0 then
peonqueued=peonqueued+1
end if
end if
end if
i=i+1
wend
end if
end if
if macromode=0 then
if catlistcnt>0 then
projcachecnt=0
aux3=projectilecount()
if aux3>0 then
if projcursor>=aux3 then
projcursor=0
end if
cnt=0
bestidx=24
if aux3<bestidx then
bestidx=aux3
end if
while cnt<bestidx
j=projcursor
projcursor=projcursor+1
if projcursor>=aux3 then
projcursor=0
end if
if projectilekind(j)=3 then
if projcachecnt<24 then
key=projcachecnt*8
tx=projectileticksleft(j)
tac(340+key)=3
tac(341+key)=projectileowner(j)
tac(342+key)=projectiletargetid(j)
tac(343+key)=projectiletargetx(j)*256+projectiletargety(j)
tac(344+key)=projectilex(j)*256+projectiley(j)
tac(345+key)=nowtick+tx
tac(346+key)=nowtick
tac(347+key)=tx
projcachecnt=projcachecnt+1
end if
end if
cnt=cnt+1
wend
end if
tac(3476)=obscount
i=0
while i<12
id=catid(i)
k=catobs(i)
if id<>0 then
if k>=0 then
if tac(3476)<=420 or projcachecnt>0 or catphase(i)=1 or(i+nowtick)mod 2=0 then
ux=obsx(k)
uy=obsy(k)
if catphase(i)=1 then
costg=nowtick-catfired(i)
if costg>=16+estdelay then
if cataimxy(i)>0 then
tx=cataimxy(i)\256
ty=cataimxy(i)mod 256
aux1=cattgt(i)
j=0
aux2=0
best=0
while j<projcachecnt and aux2=0
key=j*8
if tac(341+key)=selfseat then
flag=0
if aux1<>0 and tac(342+key)=aux1 then
flag=1
else
if tac(342+key)=0 then
costw=tac(343+key)
costf=tac(344+key)
if distance(costw\256,costw mod 256,tx,ty)<=2 then
if distance(costf\256,costf mod 256,ux,uy)<=10 then
flag=1
end if
end if
end if
end if
if flag<>0 then
costw=nowtick+tac(347+key)+8
cnt=0
while cnt<12 and flag<>0
if cnt<>i then
if catid(cnt)<>0 then
if catphase(cnt)=2 then
if cattgt(cnt)=aux1 then
bestidx=catimpact(cnt)-costw
if bestidx<0 then
bestidx=0-bestidx
end if
if bestidx<=3 then
flag=0
end if
end if
end if
end if
end if
cnt=cnt+1
wend
end if
if flag<>0 then
aux2=1
best=tac(347+key)
end if
end if
j=j+1
wend
if aux2<>0 then
catphase(i)=2
catimpact(i)=nowtick+best+8
if ecatcnt>0 then
ty=uy+(i mod 2*2-1)*2
if ty>3 then
if ty<mapdim-3 then
call offerpath(id,1,ux,ty,3,2200,24,0)
end if
end if
end if
else
if costg>=46+estdelay*2 or obsfailed(k)<>0 then
catphase(i)=0
cattgt(i)=0
cataimxy(i)=0
end if
end if
end if
end if
end if
if catphase(i)=2 then
if nowtick>=catimpact(i)then
cattgt(i)=0
cataimxy(i)=0
catphase(i)=3
end if
end if
if catphase(i)=3 then
if nowtick-catfired(i)>=136 then
catphase(i)=0
end if
end if
flag=0
if projcachecnt>0 then
j=0
aux2=0
tx=0
ty=0
best=0
cnt=0
while j<projcachecnt and aux2=0
key=j*8
daux=tac(347+key)
if daux>=deliveryticks+10 and daux<=34 then
costw=tac(343+key)
dval=costw\256-ux
drow=costw mod 256-uy
if tac(342+key)=id or dval>=-1 and dval<=1 and drow>=-1 and drow<=1 then
aux2=1
tx=costw\256
ty=costw mod 256
best=tac(344+key)
cnt=daux
end if
end if
j=j+1
wend
if aux2<>0 then
dk=cnt-deliveryticks-3
if dk>=8 then
zzrparg0=ux-tx
zzrparg1=uy-ty
zzrparg2=tx-best\256
zzrparg3=ty-best mod 256
zzrparg4=dk
if zzrparg4<=0 then
dval=0
else
zzrptmp0=zzrparg0=0
if zzrptmp0 then
zzrptmp0=zzrparg1=0
end if
if zzrptmp0 then
if zzrparg3*zzrparg3>=zzrparg2*zzrparg2 then
if zzrparg3>0 then
dval=-1
else
dval=1
end if
else
if zzrparg2<0 then
dval=-2
else
dval=2
end if
end if
else
if zzrparg0*zzrparg0>=zzrparg1*zzrparg1 then
if zzrparg0<0 then
dval=-1
else
dval=1
end if
else
if zzrparg1<0 then
dval=-2
else
dval=2
end if
end if
end if
end if
if dval<>0 then
costg=ux
costw=uy
if dval=1 then
costg=ux+2
end if
if dval=-1 then
costg=ux-2
end if
if dval=2 then
costw=uy+2
end if
if dval=-2 then
costw=uy-2
end if
if costg<4 then
costg=4
end if
if costg>mapdim-4 then
costg=mapdim-4
end if
if costw<4 then
costw=4
end if
if costw>mapdim-4 then
costw=mapdim-4
end if
rsvistile0=0
if tilevisible(costg,costw)<>0 then
rsvistile0=tilepassable(costg,costw)
end if
if rsvistile0=0 then
costg=ux+(ux-costg)
costw=uy+(uy-costw)
if costg<4 then
costg=4
end if
if costg>mapdim-4 then
costg=mapdim-4
end if
if costw<4 then
costw=4
end if
if costw>mapdim-4 then
costw=mapdim-4
end if
end if
key=id mod 512
aux1=196608+costg*256+costw
if obsidle(k)<>0 or ordtag(key)<>aux1 then
call offerpath(id,1,costg,costw,6,4000,12,aux1)
if catphase(i)=1 then
catphase(i)=0
cattgt(i)=0
cataimxy(i)=0
end if
end if
flag=1
end if
end if
end if
end if
if flag=0 and catphase(i)<>1 and(tac(3476)<=420 or pccnt>0 or(i+nowtick)mod 2=0)then
if pccnt>0 then
call cloudescape(ux,uy)
if subflag<>0 then
key=id mod 512
aux1=131072+subx*256+suby
if obsidle(k)<>0 or ordtag(key)<>aux1 then
call offerpath(id,1,subx,suby,5,3800,14,aux1)
end if
flag=1
end if
end if
call actorready(id)
if flag=0 then
if subflag<>0 then
flag=0
if clcnt>0 then
if obshp(k)*100<obsmaxhp(k)*70 then
best=999
bestidx=-1
j=0
while j<clcnt
tx=tac(140+j)\256
ty=tac(140+j)mod 256
dist=distance(ux,uy,tx,ty)
if dist<best then
if dist<=14 then
best=dist
bestidx=j
end if
end if
j=j+1
wend
if bestidx>=0 then
if best>6 then
tx=tac(140+bestidx)\256
ty=tac(140+bestidx)mod 256
call offerpath(id,1,tx,ty,4,2500,24,0)
flag=1
end if
end if
end if
end if
if flag=0 then
if catphase(i)=0 then
if actatks<3 then
if visenhallid<>0 then
if enlivecnt<=1 then
costg=visenhallx-ux
costw=visenhally-uy
dist=costg*costg+costw*costw
if dist>=16 then
if dist<=85 then
res=attackunit(id,visenhallid)
cattgt(i)=visenhallid
cataimxy(i)=visenhallx*256+visenhally
catfired(i)=nowtick
catimpact(i)=nowtick+72
catphase(i)=1
actatks=actatks+1
call setactorcd(id,28)
flag=1
end if
end if
end if
end if
if flag=0 then
if ecatcnt>0 then
if ecatcnt=1 or nowtick>=lastcatfiretick+6 then
best=9999
bestid=0
bestidx=0
j=0
while j<ecatcnt
aux1=tac(188+j)
tx=tac(200+j)\256
ty=tac(200+j)mod 256
costg=tx-ux
costw=ty-uy
dist=costg*costg+costw*costw
if dist>=16 then
if dist<=72 then
aux2=0
cnt=0
while cnt<clcnt and aux2=0
if distance(tac(140+cnt)\256,tac(140+cnt)mod 256,tx,ty)<=1 then
aux2=1
end if
cnt=cnt+1
wend
cnt=0
while cnt<12 and aux2=0
if cnt<>i then
if catid(cnt)<>0 then
if cattgt(cnt)=aux1 then
if catphase(cnt)=1 or catphase(cnt)=2 then
aux2=1
end if
end if
end if
end if
cnt=cnt+1
wend
cnt=0
while cnt<projcachecnt and aux2=0
key=cnt*8
owner=tac(341+key)
costf=1
if owner>=0 then
if owner<8 then
if enlive(owner)<>0 then
costf=0
end if
end if
end if
if costf<>0 then
if tac(342+key)=aux1 then
aux2=1
else
costf=tac(343+key)
if distance(costf\256,costf mod 256,tx,ty)<=2 then
aux2=1
end if
end if
end if
cnt=cnt+1
wend
if aux2=0 then
costf=dist
cnt=0
while cnt<eclcnt
if distance(tac(248+cnt)\256,tac(248+cnt)mod 256,tx,ty)<=1 then
costf=costf-20
end if
cnt=cnt+1
wend
if costf<best then
best=costf
bestid=aux1
bestidx=tx*256+ty
end if
end if
end if
end if
j=j+1
wend
if bestid<>0 then
res=attackunit(id,bestid)
cattgt(i)=bestid
cataimxy(i)=bestidx
catfired(i)=nowtick
lastcatfiretick=nowtick
catimpact(i)=nowtick+72
catphase(i)=1
actatks=actatks+1
call setactorcd(id,28)
flag=1
end if
end if
end if
end if
if flag=0 then
if eclcnt>0 then
best=9999
bestid=0
bestidx=0
j=0
while j<eclcnt
aux1=tac(236+j)
tx=tac(248+j)\256
ty=tac(248+j)mod 256
costg=tx-ux
costw=ty-uy
dist=costg*costg+costw*costw
if dist>=16 then
if dist<=72 then
aux2=0
if formn>=4 then
if distance(formx,formy,tx,ty)<=1 then
aux2=1
end if
end if
cnt=0
while cnt<clcnt and aux2=0
if distance(tac(140+cnt)\256,tac(140+cnt)mod 256,tx,ty)<=1 then
aux2=1
end if
cnt=cnt+1
wend
cnt=0
while cnt<12 and aux2=0
if cnt<>i then
if catid(cnt)<>0 then
if cattgt(cnt)=aux1 then
if catphase(cnt)=1 or catphase(cnt)=2 then
aux2=1
end if
end if
end if
end if
cnt=cnt+1
wend
if aux2=0 then
costf=dist
if tac(260+j)>=1024 then
costf=costf-30
end if
cnt=0
while cnt<eclcnt
if distance(tac(248+cnt)\256,tac(248+cnt)mod 256,tx,ty)<=1 then
costf=costf-20
end if
cnt=cnt+1
wend
if costf<best then
best=costf
bestid=aux1
bestidx=tx*256+ty
end if
end if
end if
end if
j=j+1
wend
if bestid<>0 then
res=attackunit(id,bestid)
cattgt(i)=bestid
cataimxy(i)=bestidx
catfired(i)=nowtick
catimpact(i)=nowtick+72
catphase(i)=1
actatks=actatks+1
call setactorcd(id,28)
flag=1
end if
end if
end if
if flag=0 then
if entwrid<>0 then
costg=entwrx-ux
costw=entwry-uy
dist=costg*costg+costw*costw
if dist>=16 then
if dist<=75 then
res=attackunit(id,entwrid)
cattgt(i)=entwrid
cataimxy(i)=entwrx*256+entwry
catfired(i)=nowtick
catimpact(i)=nowtick+72
catphase(i)=1
actatks=actatks+1
call setactorcd(id,28)
flag=1
end if
end if
end if
end if
if flag=0 then
if visenhallid<>0 then
costg=visenhallx-ux
costw=visenhally-uy
dist=costg*costg+costw*costw
if dist>=16 then
if dist<=85 then
res=attackunit(id,visenhallid)
cattgt(i)=visenhallid
cataimxy(i)=visenhallx*256+visenhally
catfired(i)=nowtick
catimpact(i)=nowtick+72
catphase(i)=1
actatks=actatks+1
call setactorcd(id,28)
flag=1
end if
end if
end if
end if
if flag=0 and gridtick=nowtick+1 then
j=0
while j<8 and flag=0
dkey=j*8
aux1=tac(dkey)
owner=tac(dkey+1)
cnt=nowtick-tac(dkey+7)
if aux1<>0 and cnt>=1 and cnt<=240 and owner>=0 and owner<8 then
if enlive(owner)<>0 then
if obsindexof(aux1)<0 then
tx=tac(dkey+3)mod 180
ty=tac(dkey+3)\180
if tileexplored(tx,ty)<>0 then
costg=ux-tx
if costg<0 then
costg=0-costg
end if
costw=uy-ty
if costw<0 then
costw=0-costw
end if
far4=(2*costg+1)*(2*costg+1)+(2*costw+1)*(2*costw+1)
aux2=2*costg-1
if aux2<0 then
aux2=0
end if
aux3=2*costw-1
if aux3<0 then
aux3=0
end if
near4=aux2*aux2+aux3*aux3
if near4>=64 and far4<=289 then
call areafriendlyclear(tx,ty,2)
if dval<>0 then
best=ux-sidedir
bestidx=uy
if best>=4 and best<=mapdim-4 then
rsvistile0=0
if tilevisible(best,bestidx)<>0 then
rsvistile0=tilepassable(best,bestidx)
end if
if rsvistile0<>0 then
if unitholdposition(id)=0 then
res=setholdposition(id,1)
tac(1536+id mod 512)=1
call setactorcd(id,deliveryticks)
flag=1
else
zzrparg0=cnt
zzrparg1=-1
zzrparg2=-1
zzrparg3=-1
zzrparg4=near4
zzrparg5=far4
zzrparg6=-1
zzrparg7=-1
zzrparg8=-1
dok=zzrparg0>=1
if dok then
dok=zzrparg0<=240
end if
if dok then
dok=zzrparg1<>0
end if
if dok then
dok=zzrparg2<>0
end if
if dok then
dok=zzrparg3<>0
end if
if dok then
dok=zzrparg4>=64
end if
if dok then
dok=zzrparg5>=zzrparg4
end if
if dok then
dok=zzrparg5<=289
end if
if dok then
dok=zzrparg6<>0
end if
if dok then
dok=zzrparg7<>0
end if
if dok then
dok=zzrparg8<>0
end if
if dok then
call offerpath(id,5,ty*180+tx,bestidx*180+best,4,2900,28,0)
flag=1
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
j=j+1
wend
end if
end if
end if
end if
if flag=0 then
tx=stagex-3*sidedir
ty=stagey+(i mod 3-1)*3
if homeemerg<>0 and homeenid<>0 then
tx=homeenx-6*sidedir
ty=homeeny+(i mod 3-1)*3
else
if opphase=1 or opphase=2 then
tx=oprvx-4*sidedir
ty=oprvy+(i mod 3-1)*3
end if
if opphase>=3 then
if sweepmode<>0 and sweepx>0 then
tx=sweepx
ty=sweepy
else
aux1=0
costg=atkx
costw=atky
if entwrid<>0 and distance(formx,formy,entwrx,entwry)<=18 then
costg=entwrx
costw=entwry
aux1=1
end if
if aux1=0 and visenhallid<>0 and distance(formx,formy,visenhallx,visenhally)<=18 then
costg=visenhallx
costw=visenhally
aux1=1
end if
if aux1=0 and distance(formx,formy,atkx,atky)<=18 then
aux1=1
end if
best=formx-costg
cnt=formy-costw
costf=best
if costf<0 then
costf=0-costf
end if
bestidx=cnt
if bestidx<0 then
bestidx=0-bestidx
end if
if bestidx>costf then
costf=bestidx
end if
if costf<2 then
best=0-sidedir*7
cnt=0
costf=7
end if
if aux1<>0 then
tx=costg+best*7\costf
ty=costw+cnt*7\costf
else
aux2=4
if catphase(i)=0 then
aux2=2
end if
if catphase(i)=3 then
aux2=3
if plan=3 then
aux2=5
end if
end if
tx=formx+best*aux2\costf
ty=formy+cnt*aux2\costf
end if
aux2=3
if plan=3 then
aux2=4
end if
bestidx=(i mod 4-1)*aux2
tx=tx-cnt*bestidx\costf-i\4*2*sidedir
ty=ty+best*bestidx\costf
end if
end if
end if
if tx<4 then
tx=4
end if
if tx>mapdim-4 then
tx=mapdim-4
end if
if ty<4 then
ty=4
end if
if ty>mapdim-4 then
ty=mapdim-4
end if
if pccnt>0 then
call cloudescape(tx,ty)
if subflag<>0 then
tx=subx
ty=suby
end if
end if
key=id mod 512
aux1=tx*256+ty
if obsidle(k)<>0 or ordtag(key)<>aux1 then
if catphase(i)=3 then
call offerpath(id,1,tx,ty,1,1050,24,aux1)
else
call offerpath(id,2,tx,ty,1,1100,24,aux1)
end if
end if
end if
end if
end if
end if
end if
end if
end if
i=i+1
wend
end if
end if
if macromode=0 and clericcnt>0 then
ux=formx-4*sidedir
uy=formy
if opphase=1 or opphase=2 then
ux=oprvx-4*sidedir
uy=oprvy
end if
if homeemerg<>0 and homeenid<>0 then
ux=homeenx-4*sidedir
uy=homeeny
end if
if ux<4 then
ux=4
end if
if ux>mapdim-4 then
ux=mapdim-4
end if
best=24
costf=researchlevel(4)
costw=ownunits
i=0
while i<clcnt
flag=0
if pccnt>0 then
call cloudescape(tac(140+i)\256,tac(140+i)mod 256)
if subflag<>0 then
flag=1
end if
end if
daux=2
if clcnt>6 or obscount>380 then
daux=4
end if
if flag<>0 or obscount<=380 and clcnt<=5 or(i+nowtick)mod daux=0 then
id=tac(128+i)
k=obsindexof(id)
if k>=0 then
if obsowner(k)=selfseat then
if flag<>0 then
key=id mod 512
aux2=131072+subx*256+suby
if obsidle(k)<>0 or ordtag(key)<>aux2 then
call offerpath(id,1,subx,suby,5,3600,12,aux2)
end if
end if
aux1=tac(152+i)
if costf>0 and(i+nowtick)mod 4=0 then
aux3=0
if aux1>=70 and aux1 mod 70>=best and costw<292 and corpcnt>0 then
aux3=1
end if
if unitautoraise(id)<>aux3 then
res=setautoraise(id,aux3)
end if
end if
call actorready(id)
if flag=0 and subflag<>0 and(obscount<=380 and clcnt<=5 or(i+nowtick)mod daux=0)then
flag=0
if unitholdfire(id)=0 then
res=setholdfire(id,1)
flag=1
end if
if flag=0 and wsid<>0 and aux1>=8 and(i+nowtick)mod 2=0 then
if researchlevel(6)>0 then
if distance(obsx(k),obsy(k),wsx,wsy)<=8 then
if cancast(id,2,wsid,0)<>0 then
res=castspell(id,2,wsid,0)
flag=1
end if
end if
end if
end if
if flag=0 and tac(4073)<>0 and nowtick>=tac(4077)and aux1>=8 then
if researchlevel(6)>0 then
if distance(obsx(k),obsy(k),tac(4074),tac(4075))<=8 then
if cancast(id,2,tac(4073),0)<>0 then
res=castspell(id,2,tac(4073),0)
tac(4077)=nowtick+deliveryticks+4
flag=1
end if
end if
end if
end if
if flag=0 and(sweepmode<>0 or opphase=4 or nowtick>=12000)and sweepx>0 and nowtick>=lastdvtick+96 then
if researchlevel(5)>0 then
if aux1>=50+best+8 then
tx=sweepx-5*sidedir
ty=sweepy
if sweepoff=1 then
tx=sweepx+5*sidedir
end if
if sweepoff=2 then
tx=sweepx
ty=sweepy+5
end if
if sweepoff=3 then
tx=sweepx
ty=sweepy-5
end if
if tx<4 then
tx=4
end if
if tx>mapdim-4 then
tx=mapdim-4
end if
if ty<4 then
ty=4
end if
if ty>mapdim-4 then
ty=mapdim-4
end if
if cancast(id,1,tx,ty)<>0 then
res=castspell(id,1,tx,ty)
lastdvtick=nowtick
sweepoff=(sweepoff+1)mod 4
flag=1
end if
end if
end if
end if
if flag=0 then
tx=ux-i\4*2*sidedir
ty=uy+(i mod 4-1)*3
if i=0 and leadcatx>0 and homeemerg=0 and opphase>=3 and distance(leadcatx,leadcaty,formx,formy)<=16 then
tx=leadcatx-3*sidedir
ty=leadcaty
else
if i>0 and costf>0 and aux1>=70+best and corpcnt>0 then
j=i mod corpcnt
aux2=tac(328+j)\256
aux3=tac(328+j)mod 256
if distance(aux2,aux3,ux,uy)<=12 then
tx=aux2
ty=aux3
end if
end if
end if
if homeemerg=0 and i<2 then
if rescueseat>=0 and rescuex>0 and i=0 then
tx=rescuex-4*sidedir
ty=rescuey
else
if tac(4078)=3 and tac(4082)>0 then
tx=tac(4082)-4*sidedir
ty=tac(4083)
end if
end if
end if
if tx<4 then
tx=4
end if
if tx>mapdim-4 then
tx=mapdim-4
end if
if ty<4 then
ty=4
end if
if ty>mapdim-4 then
ty=mapdim-4
end if
if pccnt>0 then
call cloudescape(tx,ty)
if subflag<>0 then
tx=subx
ty=suby
end if
end if
if distance(obsx(k),obsy(k),tx,ty)>4 then
call offerpath(id,1,tx,ty,1,950,18,0)
flag=2
end if
end if
if flag=1 then
call setactorcd(id,18)
end if
end if
end if
end if
end if
i=i+1
wend
end if
if macromode=0 and mgcnt>0 then
costf=2
bestid=24
key=0
bankmageid=0
bankmagemana=-1
decsubn=0
j=0
while j<mgcnt
aux2=tac(180+j)
if aux2>=50 then
decsubn=decsubn+1
end if
if aux2>bankmagemana then
bankmagemana=aux2
bankmageid=tac(164+j)
end if
j=j+1
wend
if decsubn<2 or nowtick<17280 and nowtick<18720 or researchlevel(7)=0 and researchlevel(9)=0 then
bankmageid=0
end if
i=0
while i<mgcnt
flag=0
if pccnt>0 then
call cloudescape(tac(172+i)\256,tac(172+i)mod 256)
if subflag<>0 then
flag=1
end if
end if
daux=2
if mgcnt>2 then
daux=3
end if
if mgcnt>4 or obscount>380 then
daux=4
end if
if flag<>0 or obscount<=380 and mgcnt<=2 or(i+nowtick)mod daux=0 then
id=tac(164+i)
k=obsindexof(id)
if k>=0 then
if obsowner(k)=selfseat then
if flag<>0 then
aux3=id mod 512
aux2=131072+subx*256+suby
if obsidle(k)<>0 or ordtag(aux3)<>aux2 then
call offerpath(id,1,subx,suby,5,3700,12,aux2)
end if
end if
call actorready(id)
if flag=0 and subflag<>0 and(obscount<=380 and mgcnt<=2 or(i+nowtick)mod daux=0)then
flag=0
if unitholdfire(id)=0 then
res=setholdfire(id,1)
flag=1
end if
ux=obsx(k)
uy=obsy(k)
aux1=tac(180+i)
if flag=0 and nowtick>=17280 and nowtick mod 4=0 and nowtick>=summoncasttick+estdelay+4 and aux1>=240 and decsubn>=2 and homeemerg=0 then
if researchlevel(7)>0 or researchlevel(9)>0 then
decring=0
di=-1
while di<=1
dj=-1
while dj<=1
if di<>0 or dj<>0 then
costg=ux+di
costw=uy+dj
if costg>=1 and costg<mapdim-1 and costw>=1 and costw<mapdim-1 then
if tilevisible(costg,costw)<>0 then
rsvistile0=0
if tilevisible(costg,costw)<>0 then
rsvistile0=tilepassable(costg,costw)
end if
if rsvistile0<>0 then
decring=decring+1
end if
end if
end if
end if
dj=dj+1
wend
di=di+1
wend
decocc=committedbodies
decspare=decsubn>=2
if nowtick>=18720 and aux1>=255 then
if researchlevel(9)>0 then
decreach=objid<>0 and objstalled>=720
zzrparg0=nowtick
zzrparg1=objstalled
zzrparg2=aux1
zzrparg3=decocc
zzrparg4=decring
zzrparg5=cancast(id,5,0,0)<>0
zzrparg6=decspare
zzrparg7=decreach
dok=zzrparg0>=14400
if dok then
dok=zzrparg1>=720
end if
if dok then
dok=zzrparg5<>0
end if
if dok then
dok=zzrparg6<>0
end if
if dok then
dok=zzrparg7<>0
end if
if dok then
dok=zzrparg2=255
end if
if dok then
dok=zzrparg3>=0
end if
if dok then
dok=zzrparg3<300
end if
if dok then
dok=zzrparg4>=1
end if
if dok then
res=castspell(id,5,0,0)
summoncasttick=nowtick
daemoncasttick=nowtick
pendsummonslots=pendsummonslots+1
committedbodies=committedbodies+1
j=0
aux2=0
while j<16 and aux2=0
aux3=3866+j*6
if tac(aux3+1)=0 then
tac(aux3)=id
tac(aux3+1)=1
tac(aux3+2)=nowtick+estdelay+4
tac(aux3+3)=5
aux2=1
end if
j=j+1
wend
call setactorcd(id,estdelay+10)
flag=1
end if
end if
end if
if flag=0 then
if researchlevel(7)>0 then
deccapped=committedbodies>=264 or freefood<=1
decrecent=nowtick-lastcombattick<=240
deccounter=0
j=0
while j<ecatcnt and j<4
if distance(ux,uy,tac(200+j)\256,tac(200+j)mod 256)<=9 then
deccounter=-1
end if
j=j+1
wend
zzrparg0=aux1
zzrparg1=decocc
zzrparg2=decring
zzrparg3=cancast(id,3,0,0)<>0
zzrparg4=decspare
zzrparg5=deccapped
zzrparg6=decrecent
zzrparg7=deccounter
dok=zzrparg3<>0
if dok then
dok=zzrparg4<>0
end if
if dok then
dok=zzrparg0>=240
end if
if dok then
dok=zzrparg0<=255
end if
if dok then
dok=zzrparg1>=0
end if
if dok then
dok=zzrparg1<=296
end if
if dok then
dok=zzrparg2>=4
end if
if dok then
dok=zzrparg5<>0
if dok=0 then
dok=zzrparg6<>0
end if
if dok=0 then
dok=zzrparg7<>0
end if
end if
if dok then
res=castspell(id,3,0,0)
summoncasttick=nowtick
pendsummonslots=pendsummonslots+4
committedbodies=committedbodies+4
j=0
aux2=0
while j<16 and aux2=0
aux3=3866+j*6
if tac(aux3+1)=0 then
tac(aux3)=id
tac(aux3+1)=4
tac(aux3+2)=nowtick+estdelay+4
tac(aux3+3)=3
aux2=1
end if
j=j+1
wend
call setactorcd(id,estdelay+10)
flag=1
end if
end if
end if
end if
end if
tx=0
ty=0
best=-1
if flag=0 and not(id=bankmageid and aux1<240 and decsubn>=2)and key<1 and aux1>=50 then
if researchlevel(8)>0 then
j=0
while j<ecatcnt and j<4
costg=tac(200+j)\256
costw=tac(200+j)mod 256
dist=distance(ux,uy,costg,costw)
if dist<=22 then
cnt=0
bestidx=0
while bestidx<pccnt
if distance(poisonclouds(bestidx)\256,poisonclouds(bestidx)mod 256,costg,costw)<=1 then
cnt=cnt+1
end if
bestidx=bestidx+1
wend
if cnt<costf then
aux2=120-cnt*36
if aux2>40 then
aux2=40
end if
aux3=aux2*3
if dist<=9 then
aux3=aux3+60
end if
if aux2*3>=bestid and aux3>best then
best=aux3
tx=costg
ty=costw
end if
end if
end if
j=j+1
wend
j=0
while j<eclcnt and j<6
costg=tac(248+j)\256
costw=tac(248+j)mod 256
dist=distance(ux,uy,costg,costw)
if dist<=20 then
cnt=0
bestidx=0
while bestidx<pccnt
if distance(poisonclouds(bestidx)\256,poisonclouds(bestidx)mod 256,costg,costw)<=1 then
cnt=cnt+1
end if
bestidx=bestidx+1
wend
if cnt<costf then
aux2=tac(260+j)mod 1024-cnt*36
if aux2>40 then
aux2=40
end if
if aux2>0 then
aux3=aux2*3
if tac(260+j)>=1024 then
aux3=aux3+24
end if
if dist<=9 then
aux3=aux3+55
end if
if aux2*3>=bestid and aux3>best then
best=aux3
tx=costg
ty=costw
end if
end if
end if
end if
j=j+1
wend
if tx=0 and earchcnt>=2 and obscount<=420 and(i+nowtick)mod 4=2 then
j=0
while j<earchcnt and j<6
costg=tac(224+j)\256
costw=tac(224+j)mod 256
dist=distance(ux,uy,costg,costw)
if dist<=18 then
aux2=1
bestidx=0
while bestidx<earchcnt and bestidx<8
if bestidx<>j then
if distance(tac(224+bestidx)\256,tac(224+bestidx)mod 256,costg,costw)<=1 then
aux2=aux2+1
end if
end if
bestidx=bestidx+1
wend
if aux2>=2 then
cnt=0
bestidx=0
while bestidx<pccnt
if distance(poisonclouds(bestidx)\256,poisonclouds(bestidx)mod 256,costg,costw)<=1 then
cnt=cnt+1
end if
bestidx=bestidx+1
wend
if cnt<costf then
aux3=aux2*24
if aux3>=bestid then
if dist<=9 then
aux3=aux3+50
end if
if aux3>best then
best=aux3
tx=costg
ty=costw
end if
end if
end if
end if
end if
j=j+1
wend
end if
if tx=0 then
j=0
if gridtick=nowtick+1 or nowtick mod 4=2 then
while j<8 and tx=0
dkey=j*8
if tac(dkey)<>0 and tac(dkey+2)=4 and nowtick-tac(dkey+7)<=240 then
costg=tac(dkey+3)mod 180
costw=tac(dkey+3)\180
if distance(ux,uy,costg,costw)<=18 then
cnt=0
bestidx=0
while bestidx<pccnt
aux2=poisonclouds(bestidx)\256
aux3=poisonclouds(bestidx)mod 256
if aux2>=costg-1 and aux2<=costg+2 and aux3>=costw-1 and aux3<=costw+2 then
cnt=cnt+1
end if
bestidx=bestidx+1
wend
aux2=tac(dkey+6)
if aux2<=0 then
aux2=286
end if
zzrparg0=aux2
zzrparg1=0
zzrparg2=cnt*40
zzrptmp0=zzrparg0<=0
if zzrptmp0=0 then
zzrptmp0=zzrparg2>=zzrparg0+zzrparg1
end if
if zzrptmp0 then
dval=0
else
dval=(zzrparg0+zzrparg1-zzrparg2+39)\40
end if
if dval>0 then
tx=costg-1
if ux>costg+1 then
tx=costg+2
end if
ty=costw-1
if uy>costw+1 then
ty=costw+2
end if
aux2=costg+1-(ux+1)
if ux>costg+1 then
aux2=ux-(costg+1)
else
if aux2<0 then
aux2=0
end if
end if
aux3=costw+1-(uy+1)
if uy>costw+1 then
aux3=uy-(costw+1)
else
if aux3<0 then
aux3=0
end if
end if
daux=aux2*aux2+aux3*aux3-64
zzrparg0=ux
zzrparg1=uy
zzrparg2=tx
zzrparg3=ty
zzrparg4=costg
zzrparg5=costw
zzrparg6=2
zzrparg7=2
zzrparg8=tileexplored(tx,ty)<>0
zzrparg9=daux
dok=zzrparg8<>0
if dok then
dok=zzrparg9>0
end if
if dok then
dok=zzrparg2>=0
end if
if dok then
dok=zzrparg3>=0
end if
if dok then
dok=zzrparg2<180
end if
if dok then
dok=zzrparg3<180
end if
if dok then
dok=zzrparg2>=zzrparg0-9
end if
if dok then
dok=zzrparg2<=zzrparg0+9
end if
if dok then
dok=zzrparg3>=zzrparg1-9
end if
if dok then
dok=zzrparg3<=zzrparg1+9
end if
if dok then
dok=zzrparg2>=zzrparg4-1
end if
if dok then
dok=zzrparg2<=zzrparg4+zzrparg6
end if
if dok then
dok=zzrparg3>=zzrparg5-1
end if
if dok then
dok=zzrparg3<=zzrparg5+zzrparg7
end if
if not dok then
if distance(ux,uy,tx,ty)<=9 then
best=-2
end if
end if
end if
end if
end if
j=j+1
wend
end if
end if
if tx=0 then
if entwrid<>0 then
if distance(ux,uy,entwrx,entwry)<=20 then
tx=entwrx
ty=entwry
end if
end if
end if
if tx=0 then
if eraidcnt>0 then
j=0
while j<eraidcnt and j<4 and tx=0
costg=tac(300+j)\256
costw=tac(300+j)mod 256
if distance(ux,uy,costg,costw)<=18 then
tx=costg
ty=costw
end if
j=j+1
wend
end if
end if
if tx=0 then
if visenhallid<>0 then
if distance(ux,uy,visenhallx,visenhally)<=18 then
tx=visenhallx
ty=visenhally
end if
end if
end if
end if
end if
if flag=0 then
if best<>-2 then
if key<2 then
if tx>0 then
if aux1>=50 then
if researchlevel(8)>0 then
if distance(ux,uy,tx,ty)<=9 then
if tileexplored(tx,ty)<>0 then
costg=tx
costw=ty
aux3=1
if cancast(id,4,costg,costw)<>0 then
call areafriendlyclear(costg,costw,2)
if dval<>0 then
aux3=0
else
aux3=0
if distance(formx,formy,costg,costw)<=2 then
aux3=1
end if
j=0
while j<clcnt and aux3=0
if distance(tac(140+j)\256,tac(140+j)mod 256,costg,costw)<=2 then
aux3=1
end if
j=j+1
wend
j=0
while j<12 and aux3=0
bestidx=catobs(j)
if catid(j)<>0 then
if bestidx>=0 then
if distance(obsx(bestidx),obsy(bestidx),costg,costw)<=2 then
aux3=1
end if
end if
end if
j=j+1
wend
if aux3=0 then
bestidx=0
j=ownbuildings
aux2=j+ownunits
cnt=1
if ownunits>45 then
cnt=2
end if
if ownunits>85 then
cnt=3
end if
if ownunits>125 then
cnt=4
end if
while j<aux2 and aux3=0
di=obsx(j)-costg
dj=obsy(j)-costw
if di>=-2 and di<=2 and dj>=-2 and dj<=2 then
osub=obssub(j)
if osub<>8 then
if osub=3 or osub=5 or osub=6 then
aux3=1
end if
bestidx=bestidx+1
if bestidx>=2 then
aux3=1
end if
end if
end if
j=j+cnt
wend
end if
end if
end if
if aux3=0 then
res=castspell(id,4,costg,costw)
lastpctick=nowtick
key=key+1
if pccnt<16 then
poisonclouds(pccnt)=costg*256+costw
poisonclouds(16+pccnt)=1
pccnt=pccnt+1
end if
if costg-1<pcminx then
pcminx=costg-1
end if
if costg+1>pcmaxx then
pcmaxx=costg+1
end if
if costw-1<pcminy then
pcminy=costw-1
end if
if costw+1>pcmaxy then
pcmaxy=costw+1
end if
call setactorcd(id,estdelay+8)
flag=1
end if
end if
end if
end if
end if
end if
end if
end if
end if
if flag=0 then
aux3=0
if aux1>=50 then
if tx>0 then
if researchlevel(8)>0 then
aux3=1
end if
end if
end if
if aux3<>0 then
aux2=9
if uy<ty or uy=ty and i mod 2=0 then
aux2=-9
end if
costg=tx-9*sidedir
costw=ty+aux2
if costg<4 then
costg=4
end if
if costg>mapdim-4 then
costg=mapdim-4
end if
if costw<4 then
costw=4
end if
if costw>mapdim-4 then
costw=mapdim-4
end if
best=ux-tx
cnt=uy-ty
dist=best*best+cnt*cnt
if distance(ux,uy,tx,ty)>9 or dist<100 then
if distance(ux,uy,costg,costw)>2 then
call offerpath(id,1,costg,costw,2,2200,18,0)
flag=2
end if
end if
else
costg=formx-6*sidedir
costw=formy+(i mod 2*2-1)*5
if opphase=1 or opphase=2 then
costg=oprvx-5*sidedir
costw=oprvy+(i mod 2*2-1)*5
end if
if homeemerg<>0 then
if homeenid<>0 then
costg=homeenx-8*sidedir
costw=homeeny+(i mod 2*2-1)*6
end if
end if
if costg<4 then
costg=4
end if
if costg>mapdim-4 then
costg=mapdim-4
end if
if costw<4 then
costw=4
end if
if costw>mapdim-4 then
costw=mapdim-4
end if
if distance(ux,uy,costg,costw)>4 then
call offerpath(id,1,costg,costw,1,900,20,0)
flag=2
end if
end if
end if
if flag=1 then
call setactorcd(id,estdelay+8)
end if
end if
end if
end if
end if
i=i+1
wend
end if
if macromode=0 then
earlyraidactive=0
if(seatrole=0 or seatrole=2)and(solomode=0 or opphase>=3)and nowtick>=4320 and nowtick<6000 and nowtick>=regroupuntil and plan<>2 and homeemerg=0 and homeenstr=0 and proxyid=0 and helplane<0 and rescueseat<0 and assaultcnt>=14 then
earlyraidactive=1
k=enemyoffset+seatrole
earlyraidx=enlive(8+k)-14*sidedir
earlyraidy=enlive(16+k)
if earlyraidx<8 then
earlyraidx=8
end if
if earlyraidx>mapdim-8 then
earlyraidx=mapdim-8
end if
end if
flag=0
if knightswing<>0 and knightcnt>=3 and homeemerg=0 and(homeenstr=0 or homedefstr>=defneedstr)and(nowtick<=encrosseduntil or opphase>=3 or nowtick>=7200)then
if researchlevel(3)>=1 then
flag=1
end if
end if
if flag<>0 then
if raidgoalx=0 or nowtick>=raiduntil then
raiduntil=nowtick+200
aux3=0
j=0
while j<eclcnt and aux3=0
if tac(260+j)>=1024 then
tx=tac(248+j)\256
ty=tac(248+j)mod 256
raidgoalx=tx
raidgoaly=ty
aux3=2
end if
j=j+1
wend
if aux3=0 then
if ecatcnt>0 then
if opphase>=3 then
aux3=1
tx=tac(200)\256
ty=tac(200)mod 256
raidgoalx=tx
raidgoaly=ty+12
if ty>mapdim\2 then
raidgoaly=ty-12
end if
end if
end if
end if
if aux3=0 then
raidlane=2
if focuslane=2 then
raidlane=0
end if
k=enemyoffset+raidlane
raidgoalx=enlive(8+k)-18*sidedir
raidgoaly=enlive(16+k)
end if
if raidgoalx<10 then
raidgoalx=10
end if
if raidgoalx>mapdim-10 then
raidgoalx=mapdim-10
end if
if raidgoaly<10 then
raidgoaly=10
end if
if raidgoaly>mapdim-10 then
raidgoaly=mapdim-10
end if
end if
end if
if nowtick mod 2=0 and(earlyraidactive<>0 or earlyraidcnt>0)then
i=ownbuildings
cnt=i+ownunits
while i<cnt
osub=obssub(i)
if osub=1 or osub=2 then
id=obsid(i)
key=id mod 512
if earlyraidactive<>0 then
aux2=2
if unitrole(key)=0 then
if id<>scoutid then
if earlyraidcnt<aux2 then
if assaultcnt-earlyraidcnt>=12 then
if obshp(i)*100>=obsmaxhp(i)*70 then
unitrole(key)=5
earlyraidcnt=earlyraidcnt+1
end if
end if
end if
end if
end if
else
if unitrole(key)=5 then
unitrole(key)=0
end if
end if
if unitrole(key)=5 then
call actorready(id)
if subflag<>0 then
ux=obsx(i)
uy=obsy(i)
aux1=0
if obshp(i)*100<obsmaxhp(i)*45 then
call offerpath(id,1,starthx+12*sidedir,starthy,3,2200,24,0)
aux1=1
end if
if aux1=0 then
if eraidcnt>0 then
best=999
bestid=0
j=0
while j<eraidcnt
tx=tac(300+j)\256
ty=tac(300+j)mod 256
dist=distance(ux,uy,tx,ty)
if dist<=16 then
if dist<best then
best=dist
bestid=tac(284+j)
end if
end if
j=j+1
wend
if bestid<>0 then
call offerpath(id,3,bestid,0,3,1800,18,0)
aux1=1
end if
end if
end if
if aux1=0 then
tx=earlyraidx
ty=earlyraidy
if distance(ux,uy,tx,ty)<=7 then
k=enemyoffset+seatrole
tx=enlive(8+k)-4*sidedir
ty=enlive(16+k)
end if
aux2=tx*256+ty
if obsidle(i)<>0 or ordtag(key)<>aux2 then
call offerpath(id,2,tx,ty,3,1500,24,aux2)
end if
end if
end if
end if
end if
i=i+1
wend
end if
if nowtick mod 2=0 and knightlistcnt>0 and(flag<>0 or raidercnt>0)then
cnt=0
while cnt<knightlistcnt
i=tac(316+cnt)
id=obsid(i)
key=id mod 512
if flag<>0 then
unitrole(key)=3
else
if unitrole(key)=3 then
unitrole(key)=0
end if
end if
if unitrole(key)=3 then
call actorready(id)
if subflag<>0 then
ux=obsx(i)
uy=obsy(i)
aux1=0
if aux1=0 then
if pccnt>0 then
call cloudescape(ux,uy)
if subflag<>0 then
call offerpath(id,1,subx,suby,5,3400,14,0)
aux1=1
end if
end if
end if
if aux1=0 then
if obshp(i)*100<obsmaxhp(i)*60 then
tx=starthx+10*sidedir
ty=starthy
if clcnt>0 then
tx=tac(140)\256
ty=tac(140)mod 256
end if
call offerpath(id,1,tx,ty,3,2500,24,0)
aux1=1
end if
end if
if aux1=0 then
if esoldcnt>0 then
j=0
aux2=0
while j<esoldcnt and aux2=0
tx=esoldxy(j)\256
ty=esoldxy(j)mod 256
if distance(ux,uy,tx,ty)<=4 then
aux2=1
end if
j=j+1
wend
if aux2<>0 then
tx=ux-3*sidedir
ty=uy+6
if uy>mapdim\2 then
ty=uy-6
end if
if tx<4 then
tx=4
end if
if tx>mapdim-4 then
tx=mapdim-4
end if
if ty<4 then
ty=4
end if
if ty>mapdim-4 then
ty=mapdim-4
end if
call offerpath(id,1,tx,ty,3,2600,14,0)
aux1=1
end if
end if
end if
if aux1=0 then
if eclcnt>0 or ecatcnt>0 then
best=9999
bestid=0
j=0
while j<eclcnt
tx=tac(248+j)\256
ty=tac(248+j)mod 256
dist=distance(ux,uy,tx,ty)
if dist<=36 then
costg=dist*2+tac(260+j)mod 1024\10
if tac(260+j)>=1024 then
costg=costg-28
end if
aux2=(ux+tx)\2
aux3=(uy+ty)\2
k=0
while k<esoldcnt
if distance(aux2,aux3,esoldxy(k)\256,esoldxy(k)mod 256)<=3 then
costg=costg+28
end if
k=k+1
wend
if costg<best then
best=costg
bestid=tac(236+j)
end if
end if
j=j+1
wend
j=0
while j<ecatcnt
tx=tac(200+j)\256
ty=tac(200+j)mod 256
dist=distance(ux,uy,tx,ty)
if dist<=34 then
costg=dist*2-12
aux2=(ux+tx)\2
aux3=(uy+ty)\2
k=0
while k<esoldcnt
if distance(aux2,aux3,esoldxy(k)\256,esoldxy(k)mod 256)<=3 then
costg=costg+28
end if
k=k+1
wend
if costg<best then
best=costg
bestid=tac(188+j)
end if
end if
j=j+1
wend
if bestid<>0 then
if best<92 then
call offerpath(id,3,bestid,0,3,2400,18,0)
aux1=1
end if
end if
end if
end if
if aux1=0 then
if eraidcnt>0 then
best=999
bestid=0
j=0
while j<eraidcnt
tx=tac(300+j)\256
ty=tac(300+j)mod 256
dist=distance(ux,uy,tx,ty)
if dist<=24 then
if dist<best then
best=dist
bestid=tac(284+j)
end if
end if
j=j+1
wend
if bestid<>0 then
call offerpath(id,3,bestid,0,3,2000,18,0)
aux1=1
end if
end if
end if
if aux1=0 then
if raidgoalx>0 then
if distance(ux,uy,raidgoalx,raidgoaly)>8 then
call offerpath(id,1,raidgoalx,raidgoaly,3,1700,24,0)
else
raiduntil=nowtick
end if
end if
end if
end if
end if
cnt=cnt+1
wend
end if
end if
if macromode=0 and volleyactive<>0 and shootern>0 and targetn>0 then
boundi=76000+obscount*145+ownunits*250+(clcnt+mgcnt*2)*1600
boundw=104000+obscount*200+ownunits*355+(clcnt+mgcnt*2)*2200
attempti=3000
attemptw=4200
zzrparg0=boundi
zzrparg1=boundw
zzrparg2=attempti
zzrparg3=attemptw
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>=120000
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<0
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>=160000
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<=0
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg3<=0
end if
if zzrptmp0 then
quota=0
else
zzrptmp0=(119999-zzrparg0)\zzrparg2
if zzrptmp0<(159999-zzrparg1)\zzrparg3 then
quota=(119999-zzrparg0)\zzrparg2
else
quota=(159999-zzrparg1)\zzrparg3
end if
end if
daux=12-shotn
if quota<daux then
daux=quota
end if
zzrparg0=0
zzrparg1=shootern
zzrparg2=daux
zzrparg3=pathleft
zzrptmp0=zzrparg1<=0
if zzrptmp0=0 then
zzrptmp0=zzrparg2<=0
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg0<>0
if zzrptmp0 then
zzrptmp0=zzrparg3<=0
end if
end if
if zzrptmp0 then
dval=0
else
zzrptmp0=zzrparg0<>0
if zzrptmp0 then
zzrptmp0=zzrparg3<zzrparg1
end if
if zzrptmp0 then
zzrptmp0=zzrparg3<zzrparg2
end if
if zzrptmp0 then
dval=zzrparg3
else
if zzrparg2<zzrparg1 then
dval=zzrparg2
else
dval=zzrparg1
end if
end if
end if
if dval>0 then
di=0
while di<targetn
tac(2560+di*8+7)=0
di=di+1
wend
di=0
while di<16
dkey=3968+di*4
aux3=tac(dkey)
if aux3<>0 then
if tac(dkey+2)<=nowtick or tac(dkey+1)<=0 then
tac(dkey)=0
tac(dkey+1)=0
tac(dkey+2)=0
tac(dkey+3)=0
else
dj=0
while dj<targetn
if tac(2560+dj*8)=aux3 then
tac(2560+dj*8+7)=tac(2560+dj*8+7)+tac(dkey+1)
end if
dj=dj+1
wend
end if
end if
di=di+1
wend
owner=researchlevel(0)
if owner<0 then
owner=0
end if
if owner>2 then
owner=2
end if
di=0
while di<dval and shotn<12
drow=archcursor mod shootern
archcursor=archcursor+1
if archcursor>=shootern then
archcursor=0
end if
k=tac(3610+drow)
id=obsid(k)
call actorready(id)
if subflag<>0 then
ux=obsx(k)
uy=obsy(k)
bestid=0
bestidx=-1
best=0
cnt=0
dj=0
while dj<targetn
dkey=2560+dj*8
aux2=tac(dkey+6)
costg=tac(dkey+3)
if aux2>=120 or costg<=40 then
tx=tac(dkey+1)-ux
ty=tac(dkey+2)-uy
if tx*tx+ty*ty<=10 then
costw=tac(dkey+7)
if costg<=120 then
costf=tac(2816+owner*121+costg)
else
aux1=(36+8*owner)*10
costf=(costg*115+aux1-1)\aux1
end if
zzrparg0=costw
zzrparg1=costf
dok=zzrparg0<zzrparg1
if dok then
zzrparg0=aux2
zzrparg1=costg
zzrparg2=best
zzrparg3=cnt
if zzrparg1<=0 then
dok=0
else
if zzrparg3<=0 then
dok=-1
else
dok=zzrparg0*zzrparg3>zzrparg2*zzrparg1
end if
end if
if dok then
bestid=tac(dkey)
bestidx=dj
best=aux2
cnt=costg
end if
end if
end if
end if
dj=dj+1
wend
if bestid<>0 then
tac(1024+id mod 512)=nowtick+1
if obsidle(k)<>0 or tac(2048+id mod 512)<>bestid then
res=attackunit(id,bestid)
shotn=shotn+1
actatks=actatks+1
tac(2048+id mod 512)=bestid
call setactorcd(id,deliveryticks+4)
tac(2560+bestidx*8+7)=tac(2560+bestidx*8+7)+1
dk=0
drank=-1
aux1=0
while dk<16 and aux1=0
dkey=3968+dk*4
if tac(dkey)=bestid then
tac(dkey+1)=tac(dkey+1)+1
if tac(dkey+2)<nowtick+16+deliveryticks then
tac(dkey+2)=nowtick+16+deliveryticks
end if
aux1=1
else
if tac(dkey)=0 and drank<0 then
drank=dkey
end if
end if
dk=dk+1
wend
if aux1=0 and drank>=0 then
tac(drank)=bestid
tac(drank+1)=1
tac(drank+2)=nowtick+16+deliveryticks
tac(drank+3)=0
end if
end if
end if
end if
di=di+1
wend
end if
end if
if macromode=0 then
if scoutid<>0 then
if obsindexof(scoutid)<0 then
scoutid=0
end if
end if
if scoutid=0 then
if nowtick>=2600 then
if armycnt>=6 then
i=ownbuildings
cnt=i+ownunits
while i<cnt and scoutid=0
osub=obssub(i)
if osub=1 then
id=obsid(i)
key=id mod 512
if unitrole(key)=0 then
scoutid=id
unitrole(key)=4
end if
end if
i=i+1
wend
end if
end if
end if
if minecnt>0 then
flag=0
if sweepx=0 or nowtick-sweepsince>900 then
flag=1
else
if sweepidx>=0 then
if sweepidx<minecnt then
if minevisit(sweepidx)>=sweepsince then
if nowtick-sweepsince>48 then
flag=1
end if
end if
end if
end if
end if
if flag<>0 then
call picknextsweepmine()
end if
end if
flag=0
tx=stagex
ty=stagey
sweepmode=1
k=0
while k<3
j=enemyoffset+k
if enlive(j)<>0 then
if enlive(24+j)=0 then
sweepmode=0
end if
end if
k=k+1
wend
bestidx=-1
k=0
while k<ehcnt
if enemyhalls(96+k)<>0 then
sweepmode=0
if bestidx<0 or enemyhalls(24+k)=focusenemy then
bestidx=k
end if
end if
k=k+1
wend
if homeemerg<>0 or proxyid<>0 or homeenstr>0 and homedefstr<defneedstr or homeencnt>0 and opphase<3 then
flag=1
if proxyid<>0 then
tx=proxyx
ty=proxyy
else
tx=homeenx
ty=homeeny
end if
end if
if flag=0 then
if solomode=0 then
if helplane>=0 then
if helplane<>seatrole then
if helpx>0 then
if nowtick<15000 then
if armycnt>=10 then
if armycnt<40 then
if opphase<3 or distance(formx,formy,atkx,atky)>28 then
flag=2
tx=helpx
ty=helpy
end if
end if
end if
end if
end if
end if
end if
end if
end if
if flag=0 then
if opphase=4 then
if armycnt>=5 then
flag=5
tx=atkx-12*sidedir
ty=atky
if eraidcnt>0 then
if distance(tac(300)\256,tac(300)mod 256,atkx,atky)<=18 then
tx=tac(300)\256
ty=tac(300)mod 256
end if
end if
if visenhallid<>0 then
if enlivecnt<=2 or distance(visenhallx,visenhally,atkx,atky)<=18 then
tx=visenhallx
ty=visenhally
end if
end if
end if
end if
end if
if flag=0 then
if visenhallid<>0 then
if opphase>=3 then
if armycnt>=6 then
if enlivecnt<=1 or enlivecnt=2 and distance(armycx,armycy,visenhallx,visenhally)<=48 or distance(visenhallx,visenhally,atkx,atky)<=22 then
flag=3
tx=visenhallx
ty=visenhally
end if
end if
end if
end if
if flag=0 then
if visenbldid<>0 then
if opphase>=3 then
if armycnt>=5 then
if sweepmode<>0 or enlivecnt<=1 and(tilevisible(atkx,atky)<>0 or nowtick>=16500)or enlivecnt=2 and distance(armycx,armycy,visenbldx,visenbldy)<=32 then
flag=3
tx=visenbldx
ty=visenbldy
end if
end if
end if
end if
end if
if flag=0 then
if sweepmode<>0 then
if armycnt>=5 then
flag=4
tx=sweepx
ty=sweepy
end if
end if
end if
if flag=0 then
if opphase=1 or opphase=2 then
if armycnt>=4 then
flag=3
tx=oprvx
ty=oprvy
end if
end if
end if
if flag=0 then
if opphase>=3 or solomode=0 and foodused>=unitcap-12 then
if armycnt>=5 or solomode=0 and nowtick>=7200 then
flag=3
tx=atkx
ty=atky
end if
end if
end if
if opphase<3 and tac(4085)=0 and nowtick<=tac(4090)and tac(4088)>0 and armycnt>=3 then
flag=3
tx=tac(4088)
ty=tac(4089)
end if
if flag=3 and opphase=3 and entwrid<>0 and armycnt<24 and enlivecnt>=2 and nowtick>=tac(4058)and distance(formx,formy,entwrx,entwry)<=18 and distance(entwrx,entwry,tx,ty)<=20 then
daux=0
if tilevisible(entwrx,entwry)<>0 then
if obsindexof(entwrid)<0 then
daux=1
end if
end if
if daux=0 and leadcatx>0 and tac(115)>=3 then
if distance(leadcatx,leadcaty,entwrx,entwry)<=12 then
daux=1
end if
end if
if daux=0 then
if tac(4057)=0 then
tac(4057)=nowtick
tac(4056)=nowtick
end if
if nowtick-tac(4056)>=192 then
tac(4056)=nowtick
sweepx=entwrx-8*sidedir
sweepy=entwry
end if
if nowtick-tac(4057)>=288 then
tac(4058)=nowtick+360
tac(4057)=0
end if
tx=entwrx-10*sidedir
ty=entwry
if tx<4 then
tx=4
end if
if tx>mapdim-4 then
tx=mapdim-4
end if
else
tac(4057)=0
end if
else
tac(4057)=0
end if
if(flag=0 or flag=3)and nowtick<=tac(4055)and tac(4053)>0 then
if distance(tx,ty,tac(4053),tac(4054))<=8 then
flag=3
tx=tac(4053)-10*sidedir
ty=tac(4054)
if tx<4 then
tx=4
end if
if tx>mapdim-4 then
tx=mapdim-4
end if
end if
end if
end if
if flag=1 then
if nowtick<5500 then
if armycnt<homeencnt+1 then
if peoncnt>=5 then
cnt=0
i=ownbuildings
j=i+ownunits
while i<j and cnt<4
if obssub(i)=0 then
if obscarrying(i)=0 then
if obsstate(i)<>5 then
id=obsid(i)
call actorready(id)
if subflag<>0 then
if distance(obsx(i),obsy(i),tx,ty)<=18 then
if proxyid<>0 then
call offerpath(id,3,proxyid,0,4,2800,24,0)
else
call offerpath(id,2,tx,ty,4,2600,24,0)
end if
cnt=cnt+1
end if
end if
end if
end if
end if
i=i+1
wend
end if
end if
end if
end if
if scoutid<>0 then
if sweepx>0 then
k=obsindexof(scoutid)
if k>=0 then
call actorready(scoutid)
if subflag<>0 then
costg=sweepx-5*sidedir
costw=sweepy
if sweepidx>=0 then
if sweepidx<minecnt then
aux1=minevisit(48+sweepidx)
if(aux1 and 2)<>0 and(aux1 and 4)=0 then
costg=sweepx+5*sidedir
else
if(aux1 and 2)<>0 and(aux1 and 8)=0 then
costg=sweepx
costw=sweepy+5
end if
end if
end if
end if
if costg<4 then
costg=4
end if
if costg>mapdim-4 then
costg=mapdim-4
end if
if costw<4 then
costw=4
end if
if costw>mapdim-4 then
costw=mapdim-4
end if
if obsidle(k)<>0 or distance(obsx(k),obsy(k),costg,costw)>5 then
call offerpath(scoutid,2,costg,costw,1,1400,30,0)
end if
end if
end if
end if
end if
aux1=ownbuildings
aux2=ownunits
if aux2>0 then
if combatcursor>=aux2 then
combatcursor=0
end if
bestidx=0
cnt=22
if aux2>55 then
cnt=16
end if
if aux2>110 then
cnt=10
end if
if aux2>125 and cnt>6 then
cnt=6
end if
if aux2>140 and cnt>5 then
cnt=5
end if
if aux2>165 and cnt>4 then
cnt=4
end if
if(aux2>180 or obscount>480)and cnt>3 then
cnt=3
end if
tac(3477)=0
while bestidx<cnt and bestidx<aux2
i=aux1+combatcursor
combatcursor=combatcursor+1
if combatcursor>=aux2 then
combatcursor=0
end if
bestidx=bestidx+1
osub=obssub(i)
if osub<>0 then
if osub<>3 then
if osub<>5 then
if osub<>6 then
id=obsid(i)
if id<>scoutid then
key=id mod 512
k=unitrole(key)
if k<>3 and k<>5 then
ux=obsx(i)
uy=obsy(i)
aux3=0
if pccnt>0 then
if osub=2 then
call cloudescape(ux,uy)
if subflag<>0 then
costf=131072+subx*256+suby
if obsidle(i)<>0 or ordtag(key)<>costf then
call offerpath(id,1,subx,suby,5,3000,14,costf)
end if
aux3=1
end if
end if
end if
if aux3=0 then
if homeemerg=0 then
if nowtick<=tac(4055)then
if tac(4053)>0 then
if distance(ux,uy,tac(4053),tac(4054))<=8 then
if distance(starthx,starthy,tac(4053),tac(4054))>12 then
costg=tac(4053)-11*sidedir
costw=tac(4054)
if costg<4 then
costg=4
end if
if costg>mapdim-4 then
costg=mapdim-4
end if
costf=196608+costg*256+costw
if obsidle(i)<>0 or ordtag(key)<>costf then
call offerpath(id,1,costg,costw,4,2400,12,costf)
end if
aux3=1
end if
end if
end if
end if
end if
end if
if aux3=0 and osub=2 and tac(1024+key)=nowtick+1 then
aux3=1
end if
costg=2
if osub=4 then
costg=3
end if
if osub=8 then
costg=1
end if
if k=0 then
if worstbaseidx>=0 then
if osub=1 or osub=2 or osub=4 then
costf=worstbaseidx*16
if bases(costf+7)<bases(costf+8)then
costw=bases(costf+1)
if distance(ux,uy,costw\256,costw mod 256)<=38 then
unitrole(key)=1
unitrole(512+key)=worstbasehall
bases(costf+7)=bases(costf+7)+costg
homeguardcnt=homeguardcnt+1
homeguardstr=homeguardstr+costg
k=1
end if
end if
end if
end if
end if
if k=1 then
bestid=unitrole(512+key)
costf=-1
j=0
while j<basecnt and costf<0
if bases(j*16)=bestid then
if bestid<>0 then
costf=j*16
end if
end if
j=j+1
wend
if costf<0 then
unitrole(key)=0
unitrole(512+key)=0
k=0
else
if bases(costf+4)=0 then
if bases(costf+13)=0 then
if nowtick>bases(costf+10)then
if bases(costf+7)>bases(costf+8)+2 or sweepmode<>0 then
unitrole(key)=0
unitrole(512+key)=0
bases(costf+7)=bases(costf+7)-costg
k=0
end if
end if
end if
end if
end if
end if
if aux3=0 then
if clcnt>0 then
if osub=2 or osub=4 then
costg=obshp(i)
costw=obsmaxhp(i)
if k=2 then
if costg*100>=costw*85 then
unitrole(key)=0
k=0
end if
else
costf=35
if osub=4 then
costf=65
end if
if costg*100<costw*costf then
best=999
bestid=-1
j=0
while j<clcnt
dist=distance(ux,uy,tac(140+j)\256,tac(140+j)mod 256)
if dist<best then
if dist<=14 then
best=dist
bestid=j
end if
end if
j=j+1
wend
if bestid>=0 then
unitrole(key)=2
k=2
end if
end if
end if
if k=2 then
call actorready(id)
if subflag<>0 then
best=999
bestid=-1
j=0
while j<clcnt
dist=distance(ux,uy,tac(140+j)\256,tac(140+j)mod 256)
if dist<best then
if dist<=18 then
best=dist
bestid=j
end if
end if
j=j+1
wend
if bestid<0 then
unitrole(key)=0
k=0
else
if best>5 then
call offerpath(id,1,tac(140+bestid)\256,tac(140+bestid)mod 256,2,1800,18,0)
aux3=1
end if
end if
end if
end if
end if
end if
end if
if k=6 then
if rescueseat<0 or homeemerg<>0 then
unitrole(key)=0
k=0
end if
else
if k=0 and rescueseat>=0 and reliefleft>0 and nowtick-reliefborn<=48 and(assaultcnt>10 or tac(4085)=2 and assaultcnt>2)and(osub=1 or osub=2)then
if obshp(i)*100>=obsmaxhp(i)*70 then
if distance(ux,uy,formx,formy)<=18 or distance(ux,uy,starthx,starthy)<=28 then
unitrole(key)=6
k=6
reliefleft=reliefleft-1
assaultcnt=assaultcnt-1
end if
end if
end if
end if
if aux3=0 then
if k=6 then
if rescuex>0 then
call actorready(id)
if subflag<>0 or nowtick-reliefborn<=12 then
best=262144+rescuex*256+rescuey
if obsidle(i)<>0 or ordtag(key)<>best then
call offerpath(id,2,rescuex,rescuey,4,2200,20,best)
aux3=1
end if
end if
end if
end if
end if
if k=7 then
if tac(101)=0 or unitrole(512+key)<>tac(100)then
unitrole(key)=0
unitrole(512+key)=0
k=0
end if
else
if k=0 and tac(101)<>0 and tac(113)>0 and nowtick-tac(106)<=96 and(osub=1 or osub=2)then
if obshp(i)*100>=obsmaxhp(i)*70 then
unitrole(key)=7
unitrole(512+key)=tac(100)
k=7
tac(113)=tac(113)-1
if tac(111)<24 then
tac(64+tac(111))=id
tac(111)=tac(111)+1
end if
end if
end if
end if
if aux3=0 and k=7 and tac(114)<4 then
call actorready(id)
if subflag<>0 then
costg=tac(104)mod 180
costw=tac(104)\180
dist=distance(ux,uy,costg,costw)
if dist<tac(108)then
tac(108)=dist
tac(107)=nowtick
end if
if tac(101)=2 and tac(102)>0 and dist<=10 then
if obsindexof(tac(102))>=0 then
call offerpath(id,3,tac(102),0,3,2200,24,0)
tac(114)=tac(114)+1
aux3=1
end if
end if
if aux3=0 then
best=327680+costg*256+costw
if obsidle(i)<>0 or ordtag(key)<>best then
call offerpath(id,2,costg,costw,3,2100,24,best)
tac(114)=tac(114)+1
aux3=1
end if
end if
end if
end if
if aux3=0 then
if k=1 then
call actorready(id)
if subflag<>0 then
bestid=unitrole(512+key)
costf=-1
j=0
while j<basecnt and costf<0
if bases(j*16)=bestid then
if bestid<>0 then
costf=j*16
end if
end if
j=j+1
wend
if costf>=0 then
if bases(costf+5)>0 or bases(costf+13)<>0 then
if bases(costf+13)<>0 then
costg=bases(costf+14)\256
costw=bases(costf+14)mod 256
else
costg=bases(costf+12)\256
costw=bases(costf+12)mod 256
end if
best=costg*256+costw
if obsidle(i)<>0 or ordtag(key)<>best then
call offerpath(id,2,costg,costw,4,2400,20,best)
aux3=1
end if
else
costg=bases(costf+1)\256+8*sidedir
costw=bases(costf+1)mod 256
if costg<4 then
costg=4
end if
if costg>mapdim-4 then
costg=mapdim-4
end if
if obsidle(i)<>0 then
if distance(ux,uy,costg,costw)>8 then
call offerpath(id,2,costg,costw,1,900,30,0)
aux3=1
end if
end if
end if
end if
end if
end if
end if
if aux3=0 then
if k=0 then
if tac(3477)<6 then
call actorready(id)
if subflag=0 and tac(4085)=0 and nowtick<=tac(4090)and tac(4090)-nowtick>=132 then
subflag=1
end if
if subflag<>0 then
if flag=4 and minecnt>0 then
if obsidle(i)<>0 or obsfailed(i)<>0 or ordtag(key)<65536 then
if id mod 2=0 then
j=(sweepidx+id mod 6*5+nowtick\300)mod minecnt
costf=(id+nowtick\200)mod 4
costg=minex(j)-6*sidedir
costw=miney(j)
if costf=1 then
costg=minex(j)+6*sidedir
end if
if costf=2 then
costg=minex(j)
costw=miney(j)+6
end if
if costf=3 then
costg=minex(j)
costw=miney(j)-6
end if
else
j=(id\2+nowtick\240*3)mod 36
costf=j mod 6
if sidedir=1 then
costg=mapdim-10-costf*28
else
costg=10+costf*28
end if
costw=14+j\6*28
end if
if costg<5 then
costg=5
end if
if costg>mapdim-5 then
costg=mapdim-5
end if
if costw<5 then
costw=5
end if
if costw>mapdim-5 then
costw=mapdim-5
end if
costf=65536+costg*256+costw
call offerpath(id,2,costg,costw,2,1650,30,costf)
tac(3477)=tac(3477)+1
aux3=1
end if
else
if flag=1 or flag=2 or flag=3 or flag=5 then
costg=tx
costw=ty
if flag=1 then
if hallcrisis=0 then
if proxyid=0 then
if distance(ux,uy,starthx,starthy)>62 then
costg=atkx
costw=atky
end if
end if
end if
end if
costf=costg*256+costw
if obsidle(i)<>0 or obsfailed(i)<>0 or ordtag(key)<>costf then
if obsidle(i)<>0 or obsfailed(i)<>0 then
if ordtag(key)=costf then
if distance(ux,uy,costg,costw)>8 then
if flag=3 and(opphase=1 or opphase=2)then
oprvnudge=(oprvnudge+1)mod 8
end if
costw=costw+(id mod 2*2-1)*4
if costw<4 then
costw=4
end if
if costw>mapdim-4 then
costw=mapdim-4
end if
end if
end if
end if
if flag=1 then
call offerpath(id,2,costg,costw,4,2200,24,costf)
else
if opphase<3 and tac(4085)=0 and nowtick<=tac(4090)then
call offerpath(id,1,costg,costw,3,1800,12,costf)
else
call offerpath(id,2,costg,costw,2,1600,24,costf)
end if
end if
tac(3477)=tac(3477)+1
aux3=1
end if
else
if obsidle(i)<>0 then
if distance(ux,uy,stagex,stagey)>9 then
call offerpath(id,2,stagex,stagey,1,800,30,0)
aux3=1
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
end if
wend
end if
end if
if macromode=0 and pathn>0 then
di=0
tac(3479)=9
if obscount>420 then
tac(3479)=7
end if
if obscount>480 then
tac(3479)=6
end if
while di<tac(3479)and actmicro>0
drow=-1
drank=0
daux=2000000000
dj=0
while dj<pathn
dkey=3180+dj*6
dval=tac(dkey+4)
if dval>0 then
if dval>drank or dval=drank and tac(dkey)<daux then
drank=dval
daux=tac(dkey)
drow=dj
end if
end if
dj=dj+1
wend
if drow<0 then
di=9
else
if actmicro=1 and drank<20480 then
di=9
else
dkey=3180+drow*6
tac(dkey+4)=-1
id=tac(dkey)
k=tac(dkey+1)
tx=tac(dkey+2)
ty=tac(dkey+3)
costg=tac(3420+drow)
costw=tac(3436+drow)
if k=1 or k=2 then
if tac(1536+id mod 512)<>0 then
res=setholdposition(id,0)
tac(1536+id mod 512)=0
end if
end if
if k=1 then
res=moveunit(id,tx,ty)
end if
if k=2 then
res=attackmove(id,tx,ty)
end if
if k=3 then
res=attackunit(id,tx)
actatks=actatks+1
end if
if k=4 then
res=repair(id,tx)
end if
if k=5 then
res=attackground(id,tx mod 180,tx\180)
res=queuemove(id,ty mod 180,ty\180)
actatks=actatks+1
j=0
while j<12
if catid(j)=id then
cattgt(j)=0
cataimxy(j)=tx mod 180*256+tx\180
catfired(j)=nowtick
catimpact(j)=nowtick+72
catphase(j)=1
end if
j=j+1
wend
end if
if costw<>0 then
ordtag(id mod 512)=costw
end if
call setactorcd(id,costg)
tac(1024+id mod 512)=nowtick+1
actmoves=actmoves+1
actmicro=actmicro-1
di=di+1
end if
end if
wend
end if
pathleft=actmicro-1
if pathleft<0 then
pathleft=0
end if
if macromode=0 then
if(homeemerg<>0 or homeencnt>=4 or proxyid<>0)and nowtick>=lasthelpdmtick+96 then
lasthelpdmtick=nowtick
i=0
while i<2
drow=i*48
owner=peers(drow+0)
if owner>=0 and(peers(drow+1)and 1)<>0 then
call dmpeerh2(owner,2,seatrole)
end if
i=i+1
wend
if proxyid<>0 then
call queueping(3,proxyx,proxyy,50)
else
if homeenx>0 then
call queueping(2,homeenx,homeeny,45)
else
call queueping(2,starthx,starthy,45)
end if
end if
end if
if tac(4048)>0 then
if nowtick-tac(4052)>24 then
tac(4048)=0
else
if nowtick>=lastpingtick+96 then
aux1=tac(4035)mod 3
aux2=tac(4032+aux1)
if aux2=0 or nowtick-aux2>=480 then
kind=tac(4049)
tx=tac(4050)
ty=tac(4051)
res=sendtypedmapping(tx,ty,kind)
lastpingtick=nowtick
tac(4032+aux1)=nowtick
tac(4035)=(aux1+1)mod 3
dk=tac(4035)mod 4
dkey=4036+dk*3
tac(dkey)=kind
tac(dkey+1)=tx*256+ty
tac(dkey+2)=nowtick
tac(4048)=0
txcode=kind+1
end if
end if
end if
end if
if allycnt>0 and nowtick>=lastdmtick+48 then
lastdmtick=nowtick
i=0
while i<2
drow=i*48
owner=peers(drow+0)
if owner>=0 then
aux1=peers(drow+1)
if(aux1 and 1)=0 then
if nowtick>=48 and peers(drow+16)=0 or nowtick>=144 and peers(drow+16)=1 then
call dmpeerh2(owner,0,0)
peers(drow+16)=peers(drow+16)+1
end if
else
if seatrole=1 then
call dmpeerh2(owner,1,focuslane)
end if
if opphase=1 or opphase=2 then
flag=0
if seatrole=0 and opr0<>0 or seatrole=1 and opr1<>0 or seatrole=2 and opr2<>0 then
flag=1
end if
if flag<>0 then
call dmpeerh2(owner,3,seatrole)
end if
end if
k=0
while k<3
j=enemyoffset+k
if enlive(j)<>0 and enlive(24+j)<>0 and nowtick-enlive(32+j)>180 then
call dmpeerh2(owner,5,k)
end if
k=k+1
wend
end if
end if
i=i+1
wend
end if
if allycnt>0 and formx>0 and atkx>0 then
aux2=soldcnt*100+archcnt*194+magecnt*133+knightcnt*323+catcnt*300+clericcnt*76
if aux2>0 then
kind=4
aux3=120
if opphase=1 or opphase=2 then
kind=1
aux3=72
end if
if opphase>=3 then
if entwrid<>0 and catcnt=0 then
kind=3
aux3=72
else
if distance(formx,formy,atkx,atky)<=22 then
kind=2
aux3=72
end if
end if
end if
i=0
while i<2
drow=i*48
owner=peers(drow+0)
if owner>=0 and(peers(drow+1)and 2)<>0 and nowtick>=peers(drow+44)+aux3 then
call ltsendpeer(owner,kind,atkx,atky,formx,formy,aux2)
peers(drow+44)=nowtick
end if
i=i+1
wend
end if
end if
if allycnt>0 and nowtick>=240 then
di=0
flag=1
i=0
while i<2
drow=i*48
owner=peers(drow+0)
if owner>=0 and(peers(drow+1)and 1)<>0 then
di=di+1
if owner<selfseat then
flag=0
end if
end if
i=i+1
wend
if di<allycnt and flag<>0 then
if tac(4072)=0 then
res=sendchat(-2,"Ping a target. I'll mark where I can help.")
tac(4072)=1
tac(4070)=1
tac(4071)=nowtick
else
if tac(4070)<2 and nowtick>=tac(4071)+720 and tac(4091)<>0 then
if tac(4091)>0 then
res=sendchat(-2,"Moving to my marker.")
else
res=sendchat(-2,"Too risky. I'll cover the retreat.")
end if
tac(4070)=2
tac(4071)=nowtick
end if
end if
end if
end if
if allycnt>0 and nowtick>=480 and nowtick mod 48=36 then
i=0
while i<2
drow=i*48
owner=peers(drow+0)
if owner>=0 and(peers(drow+1)and(1 or 2))=0 and peers(drow+46)<6 and peers(drow+47)<2 and nowtick>=peers(drow+45)+480 then
flag=0
if tac(4085)=1 and tac(4091)<0 and entwrid<>0 then
res=sendchat(owner,"Bringing siege. Hold behind me.")
flag=1
end if
if flag=0 and tac(4085)=4 and nowtick<=tac(4090)then
res=sendchat(owner,"Falling back. Regroup safe.")
flag=1
end if
if flag=0 and rescueseat=owner then
res=sendchat(owner,"Defending your base. Hold here.")
flag=1
end if
if flag=0 and tac(4078)=3 then
res=sendchat(owner,"Bringing healers to your front.")
flag=1
end if
if flag=0 and tac(4078)=2 then
res=sendchat(owner,"Screening your ranged line.")
flag=1
end if
if flag<>0 then
peers(drow+45)=nowtick
peers(drow+46)=peers(drow+46)+1
peers(drow+47)=peers(drow+47)+1
end if
end if
i=i+1
wend
end if
end if
sub reservespend(g,w,f)
subk=nowtick mod 16
spendring(16+subk)=spendring(16+subk)+g
spendring(32+subk)=spendring(32+subk)+w
spendring(48+subk)=spendring(48+subk)+f
spentgoldtot=spentgoldtot+g
spentwoodtot=spentwoodtot+w
spendgold=spendgold-g
if spendgold<0 then
spendgold=0
end if
spendwood=spendwood-w
if spendwood<0 then
spendwood=0
end if
freefood=freefood-f
end sub
sub actorready(aid)
subkey=aid mod 512
if cmdid(subkey)<>aid then
subflag=1
else
if nowtick>=cmdready(subkey)then
subflag=1
else
subflag=0
end if
end if
end sub
sub setactorcd(aid,cdticks)
subkey=aid mod 512
if cmdid(subkey)<>aid then
cmdid(subkey)=aid
ordtag(subkey)=0
chopmeta(subkey)=0
choptree(subkey)=-1
chopxy(subkey)=0
unitrole(subkey)=0
unitrole(512+subkey)=0
end if
cmdready(subkey)=nowtick+cdticks
end sub
sub cloudescape(ux,uy)
subflag=0
if pccnt<=0 then
exit sub
end if
zzrparg0=ux
zzrparg1=uy
zzrparg2=pcminx
zzrparg3=pcmaxx
zzrparg4=pcminy
zzrparg5=pcmaxy
dok=zzrparg0<zzrparg2
if dok=0 then
dok=zzrparg0>zzrparg3
end if
if dok=0 then
dok=zzrparg1<zzrparg4
end if
if dok=0 then
dok=zzrparg1>zzrparg5
end if
if dok then
exit sub
end if
subj=0
while subj<pccnt and subflag=0
subx=poisonclouds(subj)\256
suby=poisonclouds(subj)mod 256
subcg=poisonclouds(16+subj)
if ux-subx>=0-subcg and ux-subx<=subcg and uy-suby>=0-subcg and uy-suby<=subcg then
subflag=1
end if
subj=subj+1
wend
if subflag=0 then
exit sub
end if
subbest=0
subbestidx=0
subi=0
while subi<8 and subbest=0
subcg=ux-3*sidedir
subcw=uy
if subi=1 then
subcg=ux
subcw=uy-3
end if
if subi=2 then
subcg=ux
subcw=uy+3
end if
if subi=3 then
subcg=ux-3*sidedir
subcw=uy-3
end if
if subi=4 then
subcg=ux-3*sidedir
subcw=uy+3
end if
if subi=5 then
subcg=ux+3*sidedir
subcw=uy-3
end if
if subi=6 then
subcg=ux+3*sidedir
subcw=uy+3
end if
if subi=7 then
subcg=ux-4*sidedir
subcw=uy
end if
if subcg<4 then
subcg=4
end if
if subcg>mapdim-4 then
subcg=mapdim-4
end if
if subcw<4 then
subcw=4
end if
if subcw>mapdim-4 then
subcw=mapdim-4
end if
subk=0
subj=0
while subj<pccnt and subk=0
if distance(subcg,subcw,poisonclouds(subj)\256,poisonclouds(subj)mod 256)<=poisonclouds(16+subj)then
subk=1
end if
subj=subj+1
wend
if subk=0 then
subx=subcg
suby=subcw
subbest=1
end if
subi=subi+1
wend
if subbest=0 then
subx=ux-4*sidedir
suby=uy
if subx<4 then
subx=4
end if
if subx>mapdim-4 then
subx=mapdim-4
end if
end if
end sub
sub prodslot(bid)
subbestidx=bid mod 128
subkey=-1
subbest=-1
subj=0
while subj<4 and subkey<0
subi=(subbestidx+subj)mod 128*16
subid=prodtbl(subi)
if subid=bid then
subkey=subi
prodtbl(subi+7)=nowtick
else
if subbest<0 then
if subid=0 or nowtick-prodtbl(subi+7)>240 then
subbest=subi
end if
end if
end if
subj=subj+1
wend
if subkey<0 then
if subbest>=0 then
subkey=subbest
else
subj=0
while subj<4 and subkey<0
subi=(subbestidx+subj)mod 128*16
if prodtbl(subi+3)=0 then
subkey=subi
end if
subj=subj+1
wend
if subkey<0 then
exit sub
end if
end if
prodtbl(subkey)=bid
prodtbl(subkey+1)=0
prodtbl(subkey+2)=0
prodtbl(subkey+3)=0
prodtbl(subkey+4)=0
prodtbl(subkey+5)=0
prodtbl(subkey+6)=0
prodtbl(subkey+7)=nowtick
prodtbl(subkey+8)=-1
prodtbl(subkey+9)=0
prodtbl(subkey+10)=0
prodtbl(subkey+11)=0
prodtbl(subkey+12)=0
prodtbl(subkey+13)=-1
prodtbl(subkey+14)=0
prodtbl(subkey+15)=0
end if
end sub
sub recordmine(mid,mx,my,mg)
subkey=mid mod 64
if minehid(subkey)=mid then
subj=minehidx(subkey)
if subj>=0 then
if subj<minecnt then
minex(subj)=mx
miney(subj)=my
minegold(subj)=mg
exit sub
end if
end if
end if
subj=0
subflag=0
while subj<minecnt and subflag=0
if mineid(subj)=mid then
minex(subj)=mx
miney(subj)=my
minegold(subj)=mg
minehid(subkey)=mid
minehidx(subkey)=subj
subflag=1
end if
subj=subj+1
wend
if subflag=0 then
if minecnt<48 then
mineid(minecnt)=mid
minex(minecnt)=mx
miney(minecnt)=my
minegold(minecnt)=mg
mineminers(minecnt)=0
minevisit(minecnt)=0
minevisit(48+minecnt)=0
mineok(minecnt)=0
minehid(subkey)=mid
minehidx(subkey)=minecnt
minecnt=minecnt+1
end if
end if
end sub
sub recordenemyhall(hid,hown,hx,hy)
subj=0
subflag=0
subbestidx=-1
while subj<ehcnt and subflag=0
if enemyhalls(subj)=hid then
enemyhalls(24+subj)=hown
enemyhalls(48+subj)=hx*256+hy
enemyhalls(72+subj)=nowtick
enemyhalls(96+subj)=1
subflag=1
else
if enemyhalls(96+subj)<>0 then
if enemyhalls(subj)<0 then
if enemyhalls(24+subj)=hown then
subx=enemyhalls(48+subj)\256
suby=enemyhalls(48+subj)mod 256
if distance(subx,suby,hx,hy)<=10 then
enemyhalls(subj)=hid
enemyhalls(48+subj)=hx*256+hy
enemyhalls(72+subj)=nowtick
subflag=1
end if
end if
end if
end if
if enemyhalls(96+subj)=0 then
if subbestidx<0 then
subbestidx=subj
end if
end if
end if
subj=subj+1
wend
if subflag=0 then
if subbestidx>=0 then
enemyhalls(subbestidx)=hid
enemyhalls(24+subbestidx)=hown
enemyhalls(48+subbestidx)=hx*256+hy
enemyhalls(72+subbestidx)=nowtick
enemyhalls(96+subbestidx)=1
else
if ehcnt<24 then
enemyhalls(ehcnt)=hid
enemyhalls(24+ehcnt)=hown
enemyhalls(48+ehcnt)=hx*256+hy
enemyhalls(72+ehcnt)=nowtick
enemyhalls(96+ehcnt)=1
ehcnt=ehcnt+1
else
ehoverflow=1
end if
end if
end if
end sub
sub markresmask(rk)
subk=1
subi=0
while subi<rk
subk=subk+subk
subi=subi+1
wend
resqueuedmask=resqueuedmask or subk
end sub
sub scantrainqueue(bid)
if macromode=0 and(nowtick mod 48=19 or nowtick mod 48=43)then
if trainingrepeat(bid)<>0 then
daux=settrainingrepeat(bid,0)
end if
end if
subk=trainingcount(bid)
subbest=-1
subj=0
while subj<subk
subid=trainingkind(bid,subj)
subflag=trainingpaid(bid,subj)
obsqueuedfood=obsqueuedfood+unitfood(subid)
if macromode=0 then
subdist=trainingticket(bid,subj)
if subdist>subbest then
subbest=subdist
end if
end if
if subflag=0 then
obsunpaidgold=obsunpaidgold+unitcostgold(subid)
obsunpaidwood=obsunpaidwood+unitcostwood(subid)
end if
if subid=0 then
peonqueued=peonqueued+1
if subflag<>0 then
macropaidpeons=macropaidpeons+1
end if
end if
if subid=1 then
soldqueued=soldqueued+1
end if
if subid=2 then
archqueued=archqueued+1
end if
if subid=3 then
magequeued=magequeued+1
end if
if subid=4 then
knightqueued=knightqueued+1
end if
if subid=5 then
catqueued=catqueued+1
if macromode=0 and catprioack<2 then
daux=trainingticket(bid,subj)
if bid<>catlastackrax or daux<>catlastackticket then
catlastackrax=bid
catlastackticket=daux
catprioack=catprioack+1
if catholdrax=bid then
catholdrax=0
end if
end if
end if
end if
if subid=6 then
clericqueued=clericqueued+1
end if
subj=subj+1
wend
if macromode=0 then
call prodslot(bid)
drow=subkey
daux=0
if drow>=0 then
if prodtbl(drow+3)=1 then
if subbest>prodtbl(drow+11)or subk>prodtbl(drow+6)or nowtick>=prodtbl(drow+5)then
prodtbl(drow+3)=0
else
subid=prodtbl(drow+4)
daux=unitfood(subid)
pendingfood=pendingfood+daux
if subid=0 then
peonqueued=peonqueued+1
end if
if subid=1 then
soldqueued=soldqueued+1
end if
if subid=2 then
archqueued=archqueued+1
end if
if subid=3 then
magequeued=magequeued+1
end if
if subid=4 then
knightqueued=knightqueued+1
end if
if subid=5 then
catqueued=catqueued+1
end if
if subid=6 then
clericqueued=clericqueued+1
end if
end if
end if
end if
dk=subk
if daux>0 then
dk=dk+1
end if
if dk>2 then
dk=2
end if
tac(3455)=tac(3455)+dk
end if
end sub
sub scanresearchqueue(bid)
subid=researchkind(bid)
if subid>=0 then
call markresmask(subid)
end if
subk=queuedresearchcount(bid)
subj=0
while subj<subk
subid=queuedresearchkind(bid,subj)
if subid>=0 then
call markresmask(subid)
subcg=750
if subid=5 or subid=8 or researchlevel(subid)>=1 then
subcg=1500
end if
if subid=7 then
subcg=6000
end if
if subid=9 then
subcg=8000
end if
obsunpaidgold=obsunpaidgold+subcg
end if
subj=subj+1
wend
end sub
sub dmpeerh2(peerseat,mkind,lane)
if peerseat<0 then
exit sub
end if
if mkind=0 then
res=sendchat(peerseat,"H2 HI")
end if
if mkind=1 then
if lane=0 then
res=sendchat(peerseat,"H2 F0")
end if
if lane=1 then
res=sendchat(peerseat,"H2 F1")
end if
if lane=2 then
res=sendchat(peerseat,"H2 F2")
end if
end if
if mkind=2 then
if lane=0 then
res=sendchat(peerseat,"H2 H0")
end if
if lane=1 then
res=sendchat(peerseat,"H2 H1")
end if
if lane=2 then
res=sendchat(peerseat,"H2 H2")
end if
end if
if mkind=3 then
if lane=0 then
res=sendchat(peerseat,"H2 R0")
end if
if lane=1 then
res=sendchat(peerseat,"H2 R1")
end if
if lane=2 then
res=sendchat(peerseat,"H2 R2")
end if
end if
if mkind=4 then
if lane=0 then
res=sendchat(peerseat,"H2 GO0")
end if
if lane=1 then
res=sendchat(peerseat,"H2 GO1")
end if
if lane=2 then
res=sendchat(peerseat,"H2 GO2")
end if
end if
if mkind=5 then
if lane=0 then
res=sendchat(peerseat,"H2 C0")
end if
if lane=1 then
res=sendchat(peerseat,"H2 C1")
end if
if lane=2 then
res=sendchat(peerseat,"H2 C2")
end if
end if
end sub
sub ltparsedigits(pos,width)
subbest=0
subk=0
while subk<width
subx=asc(mid$(mail$,pos+subk,1))-48
if subx<0 or subx>9 or subbest<0 then
subbest=-1
else
subbest=subbest*10+subx
end if
subk=subk+1
wend
end sub
sub ltappendpadded(val,width)
subx=val
if subx<0 then
subx=0
end if
if width=3 and subx>999 then
subx=999
end if
if subx>999999 then
subx=999999
end if
ltpad$=trim$(str$(subx))
while len(ltpad$)<width
ltpad$="0"+ltpad$
wend
ltmsg$=ltmsg$+ltpad$
end sub
sub ltsendpeer(peerseat,ltkind,tx,ty,cx,cy,weight)
if peerseat<0 or weight<=0 or ltkind<1 or ltkind>4 then
exit sub
end if
if ltkind=1 then
ltmsg$="LTS"
end if
if ltkind=2 then
ltmsg$="LTE"
end if
if ltkind=3 then
ltmsg$="LTH"
end if
if ltkind=4 then
ltmsg$="LTM"
end if
call ltappendpadded(tx,3)
call ltappendpadded(ty,3)
call ltappendpadded(cx,3)
call ltappendpadded(cy,3)
call ltappendpadded(weight,6)
res=sendchat(peerseat,ltmsg$)
end sub
sub queueping(kind,px,py,prio)
if kind<0 or kind>6 or px<=0 or px>=mapdim or py<=0 or py>=mapdim then
exit sub
end if
subj=0
while subj<4
subkey=4036+subj*3
if tac(subkey)=kind and tac(subkey+2)>0 and nowtick-tac(subkey+2)<480 then
subx=tac(subkey+1)\256
suby=tac(subkey+1)mod 256
if distance(px,py,subx,suby)<=6 then
exit sub
end if
end if
subj=subj+1
wend
if tac(4048)<=prio or nowtick-tac(4052)>24 then
tac(4048)=prio
tac(4049)=kind
tac(4050)=px
tac(4051)=py
tac(4052)=nowtick
end if
end sub
sub pickbuilder(ax,ay)
builderid=0
subbest=999999
subk=0
dk=1
if macromode=0 and peonlistcnt>24 then
dk=2
subk=nowtick mod 2
end if
if macromode=0 and peonlistcnt>36 and obscount>450 then
dk=3
subk=nowtick mod 3
end if
while subk<peonlistcnt and subbest>20
subi=peonobs(subk)
subid=obsid(subi)
if subid<>expscoutid then
subj=obsstate(subi)
call actorready(subid)
if subflag<>0 and subj<>5 and(subj<12 or subj=14 or subj>17)then
if plannedbuildkind(subid)<0 then
di=obsx(subi)-ax
if di<0 then
di=0-di
end if
dj=obsy(subi)-ay
if dj<0 then
dj=0-dj
end if
subdist=di+dj
if obscarrying(subi)<>0 then
subdist=subdist+80
end if
if obsmineassignment(subi)<>0 then
if macromode<>0 then
subdist=subdist+500
else
subdist=subdist+120
end if
end if
if obsidle(subi)=0 then
subdist=subdist+14
end if
if subdist<subbest then
subbest=subdist
builderid=subid
end if
end if
end if
end if
subk=subk+dk
wend
end sub
sub tryplacesite(sx,sy,checklane)
if placedok<>0 then
exit sub
end if
pltries=pltries+1
if sx<2 or sy<2 or sx+sitew>=mapdim-2 or sy+sited>=mapdim-2 then
exit sub
end if
if tilevisible(sx,sy)=0 then
exit sub
end if
if canplacefor(builderid,wantkind,sx,sy)=0 then
exit sub
end if
if checklane<>0 then
siteok=1
subj=sx-1
while subj<=sx+sitew and siteok<>0
rsvistile0=0
if tilevisible(subj,sy-1)<>0 then
rsvistile0=tilepassable(subj,sy-1)
end if
rsvistile1=0
if tilevisible(subj,sy+sited)<>0 then
rsvistile1=tilepassable(subj,sy+sited)
end if
if rsvistile0=0 or rsvistile1=0 then
siteok=0
end if
subj=subj+1
wend
subj=sy
while subj<sy+sited and siteok<>0
rsvistile0=0
if tilevisible(sx-1,subj)<>0 then
rsvistile0=tilepassable(sx-1,subj)
end if
rsvistile1=0
if tilevisible(sx+sitew,subj)<>0 then
rsvistile1=tilepassable(sx+sitew,subj)
end if
if rsvistile0=0 or rsvistile1=0 then
siteok=0
end if
subj=subj+1
wend
if siteok=0 then
exit sub
end if
end if
if macromode=0 and actmicro<=0 and wantkind<>1 and wantkind<>4 and not(wantkind=0 and hallcnt=0)then
exit sub
end if
if macromode<>0 then
res=cancel(builderid)
end if
res=build(builderid,wantkind,sx,sy)
if macromode=0 and actmicro>0 then
actmicro=actmicro-1
end if
call setactorcd(builderid,estdelay+14)
if builderid=expscoutid then
expscoutid=0
end if
placedok=1
pllastkind=-1
nextbuildtick=nowtick+estdelay+4
pendbldkind=wantkind
pendblduntil=nowtick+estdelay+2
pendbldax=sx
pendblday=sy
call reservespend(buildcostgold(wantkind),buildcostwood(wantkind),0)
end sub
sub buildnearanchor(bkind,ax,ay)
placedok=0
if nowtick<nextbuildtick or pendbldkind=bkind and nowtick<pendblduntil then
exit sub
end if
if canbuild(bkind)=0 then
exit sub
end if
subcg=buildcostgold(bkind)
subcw=buildcostwood(bkind)
if spendgold<subcg or spendwood<subcw then
exit sub
end if
if macromode=0 and bkind<>1 and not(bkind=0 and hallcnt=0)then
if spendgold-farmgold-sol1holdg-catholdg<subcg or spendwood-farmwood-catholdw<subcw then
exit sub
end if
end if
if macromode=0 and defgold>0 and bkind<>1 and bkind<>4 then
subflag=1
if bkind=2 and raxcnt<2 or bkind=3 and millid=0 and homeenstr=0 and proxyid=0 or bkind=0 and(hallcnt=0 or homeenstr<4 and proxyid=0 and homeemerg=0)then
subflag=0
end if
if subflag<>0 and(spendgold-defgold<subcg or spendwood-defwood<subcw)then
exit sub
end if
end if
wantkind=bkind
wantax=ax
wantay=ay
builderid=0
if bkind=0 then
if expscoutid<>0 then
subi=obsindexof(expscoutid)
if subi>=0 then
if distance(obsx(subi),obsy(subi),ax,ay)<=20 then
builderid=expscoutid
end if
end if
end if
end if
if builderid=0 then
call pickbuilder(ax,ay)
end if
if builderid=0 then
exit sub
end if
if bkind=0 then
if tilevisible(ax,ay)=0 then
subflag=0
if expscoutid=0 then
subflag=1
else
if obsindexof(expscoutid)<0 then
subflag=1
end if
end if
if subflag<>0 and(macromode<>0 or actmicro>4)then
expscoutid=builderid
expscoutx=ax
expscouty=ay
expscoutuntil=nowtick+320
res=moveunit(builderid,ax,ay)
if macromode=0 then
actmicro=actmicro-1
end if
call setactorcd(builderid,40)
end if
exit sub
end if
end if
sitew=buildwidth(bkind)
sited=builddepth(bkind)
subx=ax
if bkind<>pllastkind or subx<>pllastax or ay<>pllastay then
pllastkind=bkind
pllastax=subx
pllastay=ay
plring=1
if bkind=0 or macromode<>0 then
plring=0
end if
plside=0
ploff=0
end if
pltries=0
subbest=14
if bkind=0 then
subbest=24
end if
if macromode<>0 then
subbest=48
end if
while plring<=12 and placedok=0 and pltries<subbest
if plring=0 then
call tryplacesite(subx,ay,0)
plring=1
plside=0
ploff=0
else
subk=2*plring
subdist=0
if plside=0 then
subdist=ploff-plring
ply=ay-plring
end if
if plside=1 then
subdist=plring
ply=ay-plring+ploff
end if
if plside=2 then
subdist=plring-ploff
ply=ay+plring
end if
if plside=3 then
subdist=0-plring
ply=ay+plring-ploff
end if
if macromode<>0 then
plx=subx+subdist
else
plx=subx-subdist*sidedir
end if
if macromode<>0 or bkind=0 or bkind=3 or plring>7 then
call tryplacesite(plx,ply,0)
else
call tryplacesite(plx,ply,1)
end if
if macromode<>0 or bkind=0 and plring<=8 or plring<=4 then
ploff=ploff+1
else
ploff=ploff+2
end if
if ploff>=subk then
ploff=0
plside=plside+1
if plside>=4 then
plside=0
plring=plring+1
end if
end if
end if
wend
if placedok=0 and plring>12 then
pllastkind=-1
nextbuildtick=nowtick+24
end if
end sub
sub buildfarmreserved()
placedok=0
if macromode<>0 or obscount>420 and nowtick mod 2=1 then
exit sub
end if
if tac(3461)>=tac(3459)then
exit sub
end if
if canbuild(1)=0 then
exit sub
end if
subcg=buildcostgold(1)
subcw=buildcostwood(1)
if spendgold<subcg or spendwood<subcw then
exit sub
end if
daux=tac(122)
suby=starthy
dval=starthx
if daux=1 and nathalldone<>0 then
dval=nathx
suby=nathy
end if
if daux=2 and outhalldone<>0 then
dval=outhx
suby=outhy
end if
if daux=3 and hallcnt>=4 then
dval=ownhalls(15)\256
suby=ownhalls(15)mod 256
end if
zzrparg0=dval
zzrparg1=-4
zzrparg2=2
zzrparg3=sidedir
zzrptmp0=zzrparg0<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0>176
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2<2
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg2>4
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<-179
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1>179
end if
if zzrptmp0 then
subx=-1
else
if zzrparg3=1 then
zzrptmp0=zzrparg0+zzrparg1<0
if zzrptmp0=0 then
zzrptmp0=zzrparg0+zzrparg1+zzrparg2>180
end if
if zzrptmp0 then
subx=-1
else
subx=zzrparg0+zzrparg1
end if
else
zzrptmp0=zzrparg3=-1
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1+4>=zzrparg2
end if
if zzrptmp0 then
zzrptmp0=zzrparg0-zzrparg1<=176
end if
if zzrptmp0 then
subx=zzrparg0-zzrparg1+4-zzrparg2
else
subx=-1
end if
end if
end if
if subx<0 then
subx=dval-4*sidedir
end if
if subx<4 then
subx=4
end if
if subx>mapdim-6 then
subx=mapdim-6
end if
if suby<4 then
suby=4
end if
if suby>mapdim-6 then
suby=mapdim-6
end if
call pickbuilder(subx,suby)
if builderid=0 then
exit sub
end if
sitew=buildwidth(1)
sited=builddepth(1)
di=tac(124)
if di<1 then
di=1
end if
dj=tac(125)
dk=tac(126)
pltries=0
daux=8
if obscount>450 then
daux=5
end if
while di<=12 and placedok=0 and pltries<daux
subk=2*di
subdist=0
if dj=0 then
subdist=dk-di
ply=suby-di
end if
if dj=1 then
subdist=di
ply=suby-di+dk
end if
if dj=2 then
subdist=di-dk
ply=suby+di
end if
if dj=3 then
subdist=0-di
ply=suby+di-dk
end if
plx=subx-subdist*sidedir
pltries=pltries+1
if plx>=2 and ply>=2 and plx+sitew<mapdim-2 and ply+sited<mapdim-2 then
if tilevisible(plx,ply)<>0 then
if tilevisible(plx+1,ply)<>0 then
if tilevisible(plx,ply+1)<>0 then
if tilevisible(plx+1,ply+1)<>0 then
if canplacefor(builderid,1,plx,ply)<>0 then
siteok=1
drow=0
while drow<12 and siteok<>0
dkey=3276+drow*8
if tac(dkey+6)>0 then
drank=tac(dkey+1)
subbest=drank mod 180-plx
if subbest<0 then
subbest=0-subbest
end if
subbestidx=drank\180-ply
if subbestidx<0 then
subbestidx=0-subbestidx
end if
if subbest<2 and subbestidx<2 then
siteok=0
end if
end if
drow=drow+1
wend
if siteok<>0 and di<=6 then
subj=plx-1
while subj<=plx+sitew and siteok<>0
rsvistile0=0
if tilevisible(subj,ply-1)<>0 then
rsvistile0=tilepassable(subj,ply-1)
end if
rsvistile1=0
if tilevisible(subj,ply+sited)<>0 then
rsvistile1=tilepassable(subj,ply+sited)
end if
if rsvistile0=0 or rsvistile1=0 then
siteok=0
end if
subj=subj+1
wend
subj=ply
while subj<ply+sited and siteok<>0
rsvistile0=0
if tilevisible(plx-1,subj)<>0 then
rsvistile0=tilepassable(plx-1,subj)
end if
rsvistile1=0
if tilevisible(plx+sitew,subj)<>0 then
rsvistile1=tilepassable(plx+sitew,subj)
end if
if rsvistile0=0 or rsvistile1=0 then
siteok=0
end if
subj=subj+1
wend
end if
if siteok<>0 then
res=build(builderid,1,plx,ply)
if actmicro>0 then
actmicro=actmicro-1
end if
call setactorcd(builderid,estdelay+14)
if builderid=expscoutid then
expscoutid=0
end if
call reservespend(subcg,subcw,0)
tac(3461)=tac(3461)+1
placedok=1
drow=0
dkey=-1
while drow<12 and dkey<0
if tac(3276+drow*8+6)=0 then
dkey=3276+drow*8
end if
drow=drow+1
wend
if dkey>=0 then
tac(dkey)=builderid
tac(dkey+1)=ply*180+plx
tac(dkey+2)=nowtick
tac(dkey+3)=0
tac(dkey+4)=0
tac(dkey+5)=nowtick+540
tac(dkey+6)=1
tac(dkey+7)=1
end if
tac(123)=0
tac(127)=0
end if
end if
end if
end if
end if
end if
end if
if di<=4 then
dk=dk+1
else
dk=dk+2
end if
if dk>=subk then
dk=0
dj=dj+1
if dj>=4 then
dj=0
di=di+1
end if
end if
wend
tac(124)=di
tac(125)=dj
tac(126)=dk
if placedok=0 then
if tac(123)=0 then
tac(123)=nowtick+48
end if
if di>12 or nowtick>=tac(123)then
tac(122)=(tac(122)+1)mod 4
tac(123)=0
tac(124)=1
tac(125)=0
tac(126)=0
tac(127)=0
end if
end if
end sub
sub pickbestmine(wx,wy)
subbestid=0
subbest=999999
subbestidx=-1
if macromode<>0 then
if mainmineidx>=0 then
if minegold(mainmineidx)>0 and mineminers(mainmineidx)<5 then
subbestid=mineid(mainmineidx)
subbestidx=mainmineidx
exit sub
end if
end if
subj=0
while subj<minecnt
if subj<>mainmineidx and minegold(subj)>0 and mineminers(subj)<6 then
subdist=distance(starthx,starthy,minex(subj),miney(subj))
if subdist<=18 and subdist<subbest then
subbest=subdist
subbestid=mineid(subj)
subbestidx=subj
end if
end if
subj=subj+1
wend
if subbestid<>0 then
exit sub
end if
if mainmineidx>=0 and minegold(mainmineidx)>0 then
subbestid=mineid(mainmineidx)
subbestidx=mainmineidx
exit sub
end if
end if
subj=0
while subj<minecnt
if mineok(subj)<>0 and mineminers(subj)<7 then
subdist=distance(wx,wy,minex(subj),miney(subj))+mineminers(subj)*8
if subdist<subbest then
subbest=subdist
subbestid=mineid(subj)
subbestidx=subj
end if
end if
subj=subj+1
wend
if subbestid=0 then
subj=0
while subj<minecnt
if minegold(subj)>0 and mineminers(subj)<8 then
subdist=distance(wx,wy,minex(subj),miney(subj))
if subdist<=42 and subdist<subbest then
subbest=subdist
subbestid=mineid(subj)
subbestidx=subj
end if
end if
subj=subj+1
wend
end if
end sub
sub tryresearch(bld,rkind,rcost,resmin)
if bld=0 then
exit sub
end if
subk=1
subi=0
while subi<rkind
subk=subk+subk
subi=subi+1
wend
if(resqueuedmask and subk)<>0 then
exit sub
end if
call prodslot(bld)
subflag=1
if nowtick<prodtbl(subkey+1)or prodtbl(subkey+8)=rkind and nowtick<prodtbl(subkey+9)then
subflag=0
end if
if subflag<>0 and defgold>0 and(homeenstr>0 or proxyid<>0 or homeemerg<>0)and spendgold-defgold<rcost then
subflag=0
end if
if subflag<>0 and spendgold-farmgold-rax1holdg-sol1holdg-catholdg>=rcost then
if researchkind(bld)<0 then
if queuedresearchcount(bld)=0 then
if trainingcount(bld)=0 then
if canqueueresearch(bld,rkind)<>0 then
res=queueresearch(bld,rkind)
prodtbl(subkey+1)=nowtick+estdelay+5
prodtbl(subkey+8)=rkind
prodtbl(subkey+9)=nowtick+estdelay+3
call markresmask(rkind)
call reservespend(rcost,0,0)
exit sub
end if
end if
end if
end if
end if
if resmin>=0 and spendgold>=resmin and resgold<rcost then
resgold=rcost
end if
end sub
sub trytrainunit(bld,ukind)
subflag=0
if bld=0 then
exit sub
end if
if macromode=0 and committedbodies>=264 then
exit sub
end if
call prodslot(bld)
if subkey<0 then
exit sub
end if
if nowtick<prodtbl(subkey+1)or macromode=0 and prodtbl(subkey+3)<>0 then
exit sub
end if
subk=trainingcount(bld)
if subk>=2 then
exit sub
end if
if subk=1 then
if trainingticks(bld)>estdelay+6 then
exit sub
end if
end if
subcg=unitcostgold(ukind)
subcw=unitcostwood(ukind)
subcf=unitfood(ukind)
if macromode<>0 then
if freefood<subcf and(foodcoming<4 or freefood<-1)then
exit sub
end if
else
if freefood<subcf then
exit sub
end if
end if
if subcg>0 and spendgold-farmgold-resgold<subcg or subcw>0 and spendwood-farmwood-reswood<subcw then
exit sub
end if
if canqueuetrain(bld,ukind)<>0 then
subbest=-1
if macromode=0 then
subj=0
while subj<subk
subdist=trainingticket(bld,subj)
if subdist>subbest then
subbest=subdist
end if
subj=subj+1
wend
end if
res=queuetrain(bld,ukind)
if ukind=0 and probeissuetick<0 then
probeissuetick=nowtick
end if
prodtbl(subkey+1)=nowtick+estdelay+4
if macromode=0 then
prodtbl(subkey+3)=1
prodtbl(subkey+4)=ukind
prodtbl(subkey+5)=nowtick+estdelay+4
prodtbl(subkey+6)=subk
prodtbl(subkey+11)=subbest
pendingfood=pendingfood+subcf
committedbodies=committedbodies+1
end if
call reservespend(subcg,subcw,subcf)
subflag=1
end if
end sub
sub picknextsweepmine()
subbest=2000000000
subbestidx=-1
subj=0
while subj<minecnt
subk=(subj+seatrole*11)mod minecnt
subx=minevisit(subk)
subdist=minevisit(48+subk)
if(subdist and 6)=6 or(subdist and 10)=10 or(subdist and 12)=12 then
subx=subx+400
end if
if sidedir=1 and minex(subk)<mapdim\2 or sidedir=-1 and minex(subk)>mapdim\2 then
subx=subx+3500
end if
suby=miney(subk)
subid=1
if suby<68 then
subid=0
end if
if suby>112 then
subid=2
end if
if enlive(enemyoffset+subid)=0 then
subx=subx+2000
end if
subflag=0
if seatrole=subid then
subflag=1
end if
if subflag=0 then
subx=subx+900
end if
if subx<subbest then
subbest=subx
subbestidx=subk
end if
subj=subj+1
wend
if subbestidx>=0 then
sweepidx=subbestidx
sweepx=minex(subbestidx)
sweepy=miney(subbestidx)
sweepsince=nowtick
end if
end sub
sub fillk95run(base,lo,hi,val)
di=lo
while di<=hi
tac(base+di)=val
di=di+1
wend
end sub
sub areafriendlyclear(cx,cy,pad)
dval=0
daux=nowtick+1
if gridtick<>daux then
exit sub
end if
di=(cx-pad)\5
if di<0 then
di=0
end if
dj=(cx+pad)\5
if dj>35 then
dj=35
end if
dk=(cy-pad)\5
if dk<0 then
dk=0
end if
drow=(cy+pad)\5
if drow>35 then
drow=35
end if
dval=1
drank=dk
while drank<=drow and dval<>0
dkey=di
while dkey<=dj and dval<>0
if field(4*(drank*36+dkey))=daux then
if field(4*(drank*36+dkey)+1)>0 then
dval=0
end if
end if
dkey=dkey+1
wend
drank=drank+1
wend
end sub
sub offerpath(actor,op,a0,a1,cls,gain,cd,tag)
if actor<=0 or pathn>=12 and cls<=1 then
exit sub
end if
zzrparg0=cls
zzrparg1=gain
zzrptmp0=zzrparg0<1
if zzrptmp0=0 then
zzrptmp0=zzrparg0>6
end if
if zzrptmp0=0 then
zzrptmp0=zzrparg1<=0
end if
if zzrptmp0 then
dval=0
else
if zzrparg1>4095 then
zzrptmp0=4095
else
zzrptmp0=zzrparg1
end if
dval=zzrparg0*4096+zzrptmp0
end if
if dval<=0 then
exit sub
end if
di=0
drow=-1
while di<pathn and drow<0
if tac(3180+di*6)=actor then
drow=di
end if
di=di+1
wend
if drow>=0 then
if dval<=tac(3180+drow*6+4)then
exit sub
end if
else
if pathn<16 then
drow=pathn
pathn=pathn+1
else
dj=0
dk=2000000000
drow=-1
while dj<16
daux=tac(3180+dj*6+4)
if daux<dk then
dk=daux
drow=dj
end if
dj=dj+1
wend
if drow<0 or dval<=dk then
exit sub
end if
end if
end if
dkey=3180+drow*6
tac(dkey)=actor
tac(dkey+1)=op
tac(dkey+2)=a0
tac(dkey+3)=a1
tac(dkey+4)=dval
tac(dkey+5)=nowtick
tac(3420+drow)=cd
tac(3436+drow)=tag
end sub
