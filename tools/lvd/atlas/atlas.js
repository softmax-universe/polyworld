'use strict';
const $ = id => document.getElementById(id);
const db = window.BATTLES, battles = db.cases, builds = db.openings.goals, all = battles.concat(builds), film = $('film');
const arenaSize = db.arenaWidth+'×'+db.arenaHeight;
const groups = ['All battles','Tier I','Tier II','Tier III','Upgrades'];
const mediaURL=(id,ext)=>'media/'+id+'.'+ext+(id.startsWith('build-')||location.protocol==='file:'?'':'?arena='+db.arenaWidth+'x'+db.arenaHeight);
const icon = name => '<svg aria-hidden="true"><use href="#i-'+name+'"/></svg>';
const fmt = n => n.toLocaleString('en-US');
const time = s => Math.floor(s / 60) + ':' + String(Math.floor(s % 60)).padStart(2, '0');
const pct = x => Math.round(100*x)+'%';
const names = {Soldiers:'Soldiers', Archers:'Archers', Riders:'Riders', Catapults:'Catapults', Necrolytes:'Necrolytes', Mages:'Warlocks', GuardTowers:'Guard towers', CannonTowers:'Cannon towers', Spiders:'Spiders'};
const pics = {Soldiers:'attack', Archers:'bow', Riders:'horse', Catapults:'catapult', Necrolytes:'health', Mages:'mana', GuardTowers:'guard_tower', CannonTowers:'tower', Spiders:'poison', Skeletons:'skull', Daemon:'fire'};
const summons = {SpidersSpell:'Spiders', DaemonSpell:'Daemon', RaiseDeadSpell:'Skeletons'};
const army = a => summons[a.summon] || names[a.kind];
const qty = a => a.deployed || a.count;
const label = a => qty(a)+' '+army(a)+(a.soldiers?' + '+a.soldiers+' Soldiers':'')+(a.healers?' + '+a.healers+(a.healers===1?' Healer':' Healers'):'');
const shorthand = a => a.soldiers ? 'Mixed army' : a.healers ? army(a)+' + healer' : army(a);
const cardname = a => a.soldiers ? (a.count+a.soldiers+(a.healers||0))+' mixed troops' : label(a);
const side = a => a.soldiers || a.healers ? 'troops' : army(a).toLowerCase();
const noun = (a,n) => n===1&&side(a).endsWith('s') ? side(a).slice(0,-1) : side(a);
const currency = a => '<span class="cost"><img src="assets/gold.png" alt="Gold "> '+fmt(a.gold)+(a.wood?' <img src="assets/wood.png" alt="Wood "> '+fmt(a.wood):'')+'</span>';
function crest(a,which) {
  return '<div class="name '+which+'"><span class="crest"><img alt="" src="assets/'+pics[summons[a.summon]||a.kind]+'.png"></span><div><strong>'+cardname(a)+'</strong>'+currency(a)+'</div></div>';
}
function topic(c){
  if(c.group===4) return c.a.research;
  if(c.a.research) return 'Full research';
  if(c.section==='Tower defenses') return c.a.kind.includes('Tower')?'Tower defense':'Siege';
  if(c.section==='Tech 3 summons') return 'Summons';
  if(c.a.healers) return 'Healing';
  if(c.a.soldiers) return 'Mixed armies';
  return 'Field combat';
}
const packageText = a => a.summon ? a.count+' '+(a.count===1?'Warlock':names[a.kind])+(a.corpses?' with '+a.corpses+' corpses':'') : '';
function explain(c) {
  const {a,b,id}=c;
  if (c.speedAfter) return 'Windrunner Training raises top speed from '+c.speedBefore.toFixed(2)+' to '+c.speedAfter.toFixed(2)+' tiles/s. Damage and armor stay the same. The clip tests whether blue wins the fight.';
  if (a.research && c.group===4) {
    const extra=b.count-a.count;
    return 'Blue buys '+a.research+' for '+fmt(a.research_gold)+' gold. '+(extra?'Purple fields '+extra+' extra '+noun(b,extra)+' instead.':'Purple fields the same number of riders without that speed increase.')+(b.research?' Both sides already have level 1.':'');
  }
  if(a.research) return 'Blue pays for both levels of archer damage and armor. Purple spends its budget on unupgraded riders.';
  if(a.summon){
    const spell = a.summon==='RaiseDeadSpell'?'raise '+a.deployed+' skeletons from staged corpses':a.summon==='DaemonSpell'?'summons a daemon':'summon '+a.deployed+' spiders';
    return a.count+' '+(a.count===1?'warlock':names[a.kind].toLowerCase())+' '+spell+'. '+(b.summon?packageText(b)+' '+(b.corpses?'raise ':'summon ')+label(b).toLowerCase()+'. ':'')+'Casters withdraw after casting.';
  }
  if(id.startsWith('archers7-')) return 'Archers fire as they fall back. The gold line marks the edge of the arena. Can the Soldiers close the gap before the Archers eliminate them?';
  if(id.startsWith('soldiers17-')) return 'Soldiers keep attacking even when wounded. They must corner and eliminate every Archer.';
  if(id.startsWith('healer-screen')) return 'Six soldiers screen six archers and two auto-healing Necrolytes. Watch whether the riders can break through to the back line.';
  if(a.soldiers) return 'Four archers open with a volley. Five soldiers advance to intercept the enemy while the archers fall back behind them.';
  if(a.healers) return 'Blue brings '+a.healers+' auto-healing '+(a.healers===1?'Necrolyte':'Necrolytes')+(a.healers_prepared?' at full mana':'')+'. Purple buys more '+army(b).toLowerCase()+'. '+(a.research_gold?'Blue pays to unlock Flesh Bind.':'Flesh Bind is already unlocked.');
  if(c.formation==='split-riders') return 'The riders split into two wings to limit splash damage. They have to destroy both cannon towers before time runs out.';
  if(a.kind.includes('Tower')) return 'Two completed towers face a wave of '+army(b).toLowerCase()+'. The defense holds if it wins, draws or lasts three minutes.';
  if(a.kind==='Catapults') return 'Catapults advance into firing range against a line of '+army(b).toLowerCase()+'. Watch how quickly the siege fire brings down each tower.';
  if(b.kind.includes('Tower')) return 'The '+army(a).toLowerCase()+' advance on '+b.count+' completed '+army(b).toLowerCase()+'. They must destroy every tower within three minutes.';
  if(b.kind==='Catapults') return a.kind==='Archers'?'Archers dodge incoming stones as they move into bow range. Watch how many can fire before the next volley.':'The '+army(a).toLowerCase()+' rush four catapults across open ground. Watch how much damage the opening volley does before contact.';
  if(a.kind==='Riders') return 'Five riders try to close on nine archers before the retreating line can wear them down. The armies cost almost the same.';
  if(a.kind==='Spiders') return 'Four spiders start in the arena without a summoner. This older test isolates the fighting strength of the spiders themselves.';
  return 'Two lines advance into contact. Watch whether the soldiers can surround the riders before the mounted charge breaks their formation.';
}
function goalText(c){
  if(c.build)return buildGoal(c);
  const team=c.a.research?'upgraded '+army(c.a).toLowerCase():c.a.soldiers||c.a.healers?'the blue army':c.a.summon==='DaemonSpell'?'the Daemon':army(c.a).toLowerCase();
  if(c.goal==='holdA')return 'Defend the towers for 180s or win';
  return 'Win with '+team;
}
function flag(c){
  return icon(c.passed?'check':'close')+(c.passed?'Goal met':'Goal missed');
}
function groupTarget(c){
  if(c.speedAfter)return null;
  return c.group===4?Math.floor(c.trials.length/2)+1:Math.ceil(db.target*c.trials.length);
}
function verdict(c){
  const total=c.trials.length, n=groupTarget(c);
  if(!n)return c.met+' / '+total+' blue wins · Speed comparison';
  return c.met+' / '+total+' met the goal · '+n+' needed';
}
function strip(c){
  return '<div class="strip" aria-label="'+c.wA+' blue wins, '+c.wB+' purple wins, '+c.other+' undecided">'+c.trials.map(t=>'<i class="'+t[2]+'" title="Seed '+t[0]+(t[1]?', reversed':'')+' · '+outcome(t[2])+'"></i>').join('')+'</div>';
}
function outcome(o){return ({'A':'Blue wins','B':'Purple wins',timeout:'Time limit',draw:'Draw'})[o]}
function result(c){return c.trials.find(t=>t[0]===1&&!t[1])}
function resourceTotal(a){return fmt(a.gold)+' gold'+(a.wood?' + '+fmt(a.wood)+' wood':'')+' ('+fmt(a.cost)+' equivalent)'}
const stat=(c,s)=>pct(c[s]/c.trials.length);
const nums=['','I','II','III'];
let selected, buildMode=false, group=0, visible=battles, playingBeforeSeek=false, pending=null, messageTimer;
for(const [index,c] of all.entries()){
  c.build=!!c.events;
  c.passed=c.build?c.completed:result(c)[6];
  if(c.build){c.index=index;prepareBuild(c);continue}
  c.index=index; c.wA=c.trials.filter(t=>t[2]==='A').length; c.wB=c.trials.filter(t=>t[2]==='B').length;
  c.other=c.trials.length-c.wA-c.wB; c.met=c.trials.filter(t=>t[6]).length;
  c.text=[c.id,c.section,topic(c),label(c.a),label(c.b),packageText(c.a),packageText(c.b),c.a.research||'',groups[c.group],c.a.healers?'healing necrolytes':''].join(' ').toLowerCase();
}
const reel=document.createElement('video');
reel.muted=true;reel.loop=true;reel.playsInline=true;
reel.setAttribute('aria-hidden','true');
let previewTimer,previewCard;
function stopPreview(){
  clearTimeout(previewTimer);previewCard=null;
  if(reel.parentNode){reel.pause();reel.removeAttribute('src');reel.load();reel.remove()}
}
function previewCardAt(card){
  if(!matchMedia('(hover:hover) and (prefers-reduced-motion: no-preference)').matches||!film.paused)return;
  stopPreview();previewCard=card;
  previewTimer=setTimeout(()=>{
    if(previewCard!==card||!card.isConnected)return;
    reel.src=mediaURL(card.dataset.id,'mp4');
    card.querySelector('.visual').append(reel);
    reel.play().catch(()=>{});
  },450)
}
$('grid').addEventListener('pointerover',e=>{
  const card=e.target.closest('.card');if(card&&card!==previewCard)previewCardAt(card)
});
$('grid').addEventListener('pointerout',e=>{
  if(previewCard&&!previewCard.contains(e.relatedTarget))stopPreview()
});
function gallery(){
  stopPreview();
  const term=$('search').value.trim().toLowerCase().split(/\s+/);
  const status=$('status').value;
  visible=(buildMode?builds:battles).filter(c=>(!group||c.group===group)&&term.every(t=>c.text.includes(t))&&
    (buildMode||status==='all'||c.passed===(status==='met')));
  const score={close:c=>Math.abs(c.wA-c.wB),quick:c=>result(c)[3],long:c=>-result(c)[3],miss:c=>c.met,order:c=>c.index}[$('sort').value];
  if(!buildMode)visible.sort((a,b)=>score(a)-score(b)||a.index-b.index);
  $('count').textContent=visible.length;
  $('empty').hidden=!!visible.length;
  $('grid').innerHTML=visible.map(c=>{
    const title=c.build?c.title:label(c.a)+' versus '+label(c.b)+', '+topic(c);
    const main=c.build?buildCard(c):
      '<span class="cardtitle"><span>'+cardname(c.a)+'</span><i>vs</i><span>'+cardname(c.b)+'</span></span>'+strip(c)+
      '<span class="bottom"><span class="blue">'+stat(c,'wA')+'</span><span class="type">'+topic(c)+'</span><span class="pink">'+stat(c,'wB')+'</span></span>'+
      '<span class="cardGoal">'+icon('target')+'<span>'+goalText(c)+'</span><strong>'+c.met+'/'+c.trials.length+'</strong></span>';
    return '<button class="card '+(c.passed?'pass':'fail')+'" data-id="'+c.id+'" aria-current="'+(selected===c)+'" aria-label="Play '+title+'. '+goalText(c)+'. '+(c.passed?'Goal met':'Goal missed')+'">'+
      '<span class="visual"><img loading="lazy" decoding="async" src="'+mediaURL(c.id,'png')+'" alt=""><span class="badge">'+(c.build?'Build order':groups[c.group])+'</span><span class="flag">'+flag(c)+'</span>'+
      '<span class="duration">'+time(Math.ceil(c.frames.length/c.fps))+'</span><span class="playmini">'+icon('play')+'</span></span>'+
      '<span class="cardbody">'+main+'</span></button>';
  }).join('');
  for(const b of $('tabs').children)b.setAttribute('aria-pressed',Number(b.dataset.group)===group);
  updateArrows();
}
function changeSection(isBuild){
  buildMode=isBuild;
  $('battlesTab').setAttribute('aria-pressed',!buildMode);
  $('buildsTab').setAttribute('aria-pressed',buildMode);
  $('browseTitle').textContent=isBuild?'Build orders':'Matchups';
  $('search').placeholder=isBuild?'Search units or buildings':'Search units or upgrades';
  $('search').value='';$('status').value='all';$('sort').value='order';group=0;
  for(const el of document.querySelectorAll('.tools .sort,#tabs'))el.hidden=isBuild;
  $('buildIntro').hidden=!isBuild;
  gallery();
}
function updateArrows(){for(const name of ['next','prev'])$(name).disabled=!visible.length||(visible.length===1&&selected===visible[0])}
function setMoment(c){
  const maxA=Math.max(...c.frames.map(f=>f[1])),maxB=Math.max(...c.frames.map(f=>f[2]));
  const ready=c.frames.findIndex(f=>f[1]===maxA&&f[2]===maxB);
  const idx=c.frames.findIndex((f,i)=>i>ready&&(f[1]<maxA||f[2]<maxB));
  const m=$('moment');m.hidden=idx<0||ready<0;
  if(m.hidden)return;
  const [tick,a,b]=c.frames[idx],blue=a<maxA;
  const lost=blue?c.a:c.b,structure=lost.kind.endsWith('Towers');
  const desc=(blue&&b<maxB)?'Both armies take losses':'First '+(blue?'blue':'purple')+(structure?' tower falls':' casualty');
  m.innerHTML=icon('play')+'<span>'+time(tick/db.tickRate)+' in game</span> '+desc;
  m.onclick=()=>{seekAt(Math.max(0,idx-c.fps*0.85)/c.frames.length);play()};
}
function pick(c,autoplay=false,scroll=false,save=true){
  if(!c)return;
  const fromChart=!$('counters').hidden;
  if(fromChart){
    $('counters').hidden=true;
    $('featured').hidden=$('browse').hidden=false;
    $('countersTab').setAttribute('aria-pressed',false);
    document.querySelector('footer a').hidden=false;
  }
  stopPreview();film.pause();
  if(fromChart||!selected||c.build!==buildMode)changeSection(c.build);
  selected=c;
  $('featured').classList.toggle('pass',c.passed);
  $('featured').classList.toggle('fail',!c.passed);
  $('featured').classList.toggle('opening',c.build);
  $('featured').setAttribute('aria-label',c.build?'Selected build order':'Selected battle');
  $('steps').hidden=!c.build;$('scores').hidden=c.build;$('buildCue').hidden=true;
  $('moment').hidden=true;
  $('clipMark').innerHTML=flag(c);
  $('goal').innerHTML='<div class="seal">'+icon(c.passed?'check':'close')+'</div><div><span class="label">'+
    (c.passed?'Goal met':'Goal missed')+(c.build?' · Opening':' · Recorded trial')+'</span><strong>'+goalText(c)+'</strong></div>';
  if(!c.build)setMoment(c);
  if(save&&location.hash!=='#'+c.id)history.pushState(null,'','#'+c.id);
  film.pause(); pending=null;
  film.poster=mediaURL(c.id,'png'); film.src=mediaURL(c.id,'mp4'); film.load(); film.playbackRate=Number($('speed').value);
  film.setAttribute('aria-label',c.build?'Build order for '+c.title:label(c.a)+' versus '+label(c.b)+'. '+explain(c));
  $('download').href=film.src;$('download').download=c.id+'.mp4';
  if(c.build){
    renderBuild(c);
  }else{
  $('details').innerHTML=icon('data')+'Trial breakdown'+icon('arrow');
  $('context').innerHTML=groups[c.group]+' <i></i> '+topic(c)+' <i></i> '+arenaSize;
  let left=shorthand(c.a),right=shorthand(c.b);
  if(c.a.research){left=cardname(c.a);right=cardname(c.b)}
  $('title').innerHTML=left+' <em>vs</em> '+right;
  $('title').classList.toggle('long',(left+right).length>21);
  $('brief').textContent=explain(c);
  $('scores').innerHTML=crest(c.a,'a')+crest(c.b,'b')+'<div class="wins"><b class="blue">'+stat(c,'wA')+'</b><span>Win rate · '+c.trials.length+' trials</span><b class="pink">'+stat(c,'wB')+'</b></div>'+strip(c);
  const target=groupTarget(c);
  $('scores').insertAdjacentHTML('beforeend','<div class="summary">'+
    (target?'<span class="'+(c.met>=target?'meets':'misses')+'">'+icon(c.met>=target?'check':'close')+(c.met>=target?'Pass':'Fail')+'</span>':'')+verdict(c)+'</div>');
  }
  $('live').hidden=true;
  $('end').hidden=true;
  $('speedNote').textContent=c.speed+'× simulation';
  $('time').textContent='0:00 / '+time(Math.ceil(c.frames.length/c.fps));
  $('seek').value=0;$('seek').style.setProperty('--p','0%');
  document.querySelectorAll('.card').forEach(b=>b.setAttribute('aria-current',b.dataset.id===c.id));
  document.title=(c.build?c.title+' · Build order':label(c.a)+' vs '+label(c.b))+' · Balance Atlas';
  updateArrows(); refresh();
  if(scroll)$('featured').scrollIntoView({block:'start',behavior:matchMedia('(prefers-reduced-motion: reduce)').matches?'instant':'smooth'});
  if(autoplay)play();
}
function next(offset){
 const i=visible.indexOf(selected);
 pick(visible[(i<0?(offset>0?0:visible.length-1):(i+offset+visible.length)%visible.length)],!film.paused);
}
function notice(text){$('toast').textContent=text;$('toast').hidden=false;clearTimeout(messageTimer);messageTimer=setTimeout(()=>$('toast').hidden=true,2700)}
function play(){
  selected.pinned=null;stopPreview();
  if(film.ended)film.currentTime=0;
  film.play().catch(e=>{if(e.name!=='AbortError')notice('Press play or download the MP4 to watch.');});
}
function toggle(){if(film.paused)play();else film.pause()}
function refresh(){
  const c=selected;if(!c)return;
  const fraction=film.duration?film.currentTime/film.duration:0;
  const [tick,a,b,ahp,bhp]=c.frames[Math.min(c.frames.length-1,Math.floor(film.currentTime*c.fps))];
  const showing=!film.paused||film.currentTime>0;
  $('live').hidden=!showing;
  $('clipMark').hidden=showing&&!film.ended;
  if(c.build)buildPlayback(c,[tick,a,b,ahp,bhp],showing);
  else{
  $('liveA').textContent=!a&&c.a.summon&&tick<db.tickRate?'Casting…':a+' '+noun(c.a,a)+' · '+ahp+' HP';
  $('liveB').textContent=!b&&c.b.summon&&tick<db.tickRate?'Casting…':b+' '+noun(c.b,b)+' · '+bhp+' HP';
  $('speedNote').textContent=showing?time(tick/db.tickRate)+' in game · '+c.speed+'×':'Seed 1 · '+c.speed+'× simulation';
  }
  $('time').textContent=time(film.ended?Math.ceil(c.frames.length/c.fps):film.currentTime)+' / '+time(Math.ceil(c.frames.length/c.fps));
  $('seek').value=Math.round(fraction*10000);$('seek').style.setProperty('--p',100*fraction+'%');
  $('seek').setAttribute('aria-valuetext',time(tick/db.tickRate)+' in game');
  $('end').hidden=!film.ended;
  if(film.ended)$('end').textContent=c.build?'Completed in '+stamp(c.ticks):outcome(result(c)[2])+' · '+result(c)[3]+'s in game';
  const state=film.ended?'loop':film.paused?'play':'pause';
  if($('toggle').dataset.state!==state){
    $('toggle').dataset.state=state;
    $('toggle').innerHTML=icon(state);
    $('toggle').setAttribute('aria-label',film.ended?'Replay':film.paused?'Play':'Pause');
    $('center').innerHTML=icon(state);
    $('center').hidden=!film.paused;
    $('center').setAttribute('aria-label',film.ended?'Replay battle':'Play battle');
  }
}
function modal(title,html){
  film.pause();$('modal-title').textContent=title;$('body').innerHTML=html;
  $('dialog').showModal();$('dialog').scrollTop=0;
}
function explainMethod(){
  modal('How it works','<h3>Counter chart</h3><p>Results arrows point from the side that won at least 75% of trials toward its opponent. Goals show which side the rule asks to win or hold. Two arrowheads mean different army sizes favor opposite sides. A dotted line without an arrow means neither side reached the win threshold. Select a pair to check the armies, costs and videos. Mixed groups and upgrades cannot establish a direct counter. Summons fight after their casters withdraw.</p>'+
    '<h3>Read the recording</h3><p>A green check and border mean the recorded trial met the goal. A red cross and border mean it missed. The filter follows the recording. Blue is the side being tested. A win requires eliminating the opposing force. Holding allows a draw or timeout. Field battles take place in a '+arenaSize+' arena. The gold line marks the boundary. A timeout never counts as a field win.</p>'+
    '<h3>Compare all 16 trials</h3><p>Each battle has one video, the first trial with seed 1 and blue on the left. The bars cover eight seeds played from both sides. Each segment is a blue win, purple win or a gray draw or timeout. The separate sample result requires 12 of 16 trials to meet the tier goal. A single recording can differ from that result.</p>'+
    '<h3>Upgrade comparisons</h3><p>The ten cells use the army sizes from the upgrade poster. Upgraded units face extra troops of similar cost. Nine wins are needed for a majority. The two Rider speed comparisons show the change in speed alongside the fight, with no overall win threshold. Costs count one wood as half a gold.</p>'+
    '<h3>Build orders</h3><p>These are the fastest completed openings among the poster’s shortlisted one- and two-Hall plans replayed on Battle Map, seed 42, with an idle opponent. Click a step to pause there. Show completions to see when training, research and construction finish. Times use the game clock.</p>'+
    '<p>Space pauses the video. Arrow keys seek. F toggles fullscreen.</p><a href="battles.csv?v=5" download>Download '+fmt(battles.length*db.seeds*2)+' trials as CSV ↓</a>');
}
function breakdown(){
  if(selected.build){buildDetails(selected);return}

  const c=selected, t=result(c);
  let text='<h3>'+topic(c)+' · '+groups[c.group]+'</h3>';
  for(const [armyData,color] of [[c.a,'blue'],[c.b,'pink']]){
    text+='<p><span class="'+color+'">'+label(armyData)+'</span> '+(armyData.research?' · '+armyData.research:'')+(armyData.summon?' · '+packageText(armyData):'')+'<br>'+resourceTotal(armyData)+'</p>';
  }
  text+='<h3>'+c.met+' of '+c.trials.length+' trials met the goal</h3><p>'+goalText(c)+'. Blue won '+c.wA+', purple won '+c.wB+', and '+c.other+' ended without a winner. The highlighted row is the recorded battle.'+(c.healed?' Healers restored '+fmt(c.healed)+' HP in this recording.':'')+'</p>';
  text+='<table><thead><tr><th>Seed</th><th>Blue starts</th><th>Outcome</th><th>Time</th><th>Left¹</th><th>Goal</th></tr></thead><tbody>'+c.trials.map(r=>'<tr class="'+(r===t?'active':'')+'"><td>'+r[0]+'</td><td>'+(r[1]?'Right':'Left')+'</td><td class="'+(r[2]==='A'?'blue':r[2]==='B'?'pink':'')+'">'+outcome(r[2])+'</td><td>'+r[3].toFixed(2)+'s</td><td>'+r[4]+' / '+r[5]+'</td><td>'+(r[6]?'Yes':'No')+'</td></tr>').join('')+'</tbody></table><p>¹ Surviving units or towers, blue / purple. Time is measured in simulation seconds.</p><a href="'+mediaURL(c.id,'mp4')+'" download>Download this battle ↓</a>';
  modal('Trial breakdown',text);
}
function fullscreen(){
 if(document.fullscreenElement)document.exitFullscreen();
 else if($('player').requestFullscreen)$('player').requestFullscreen().catch(()=>notice('Fullscreen is unavailable in this browser.'));
 else if(film.webkitEnterFullscreen)film.webkitEnterFullscreen();
}
$('battlesTab').querySelector('span').textContent=battles.length;
$('buildsTab').querySelector('span').textContent=builds.length;
$('battlesTab').onclick=()=>{if(buildMode||!$('counters').hidden)pick(battles[0])};
$('buildsTab').onclick=()=>{if(!buildMode||!$('counters').hidden)pick(builds[0])};
$('countersTab').onclick=()=>{if($('counters').hidden)openCounters(true)};
$('status').onchange=gallery;
$('stepList').onclick=e=>{const button=e.target.closest('[data-line]');if(button)jumpStep(+button.dataset.line)};
$('showDone').onchange=()=>{showSteps(selected);refresh()};
$('tabs').innerHTML=groups.map((g,i)=>'<button data-group="'+i+'">'+g+'</button>').join('');
$('tabs').onclick=e=>{const item=e.target.closest('button');if(item){group=Number(item.dataset.group);gallery()}};
$('search').oninput=gallery;
$('sort').onchange=gallery;
$('reset').onclick=()=>{$('status').value='all';group=0;$('search').value='';$('sort').value='order';gallery()};
$('grid').onclick=e=>{const card=e.target.closest('.card');if(card)pick(all.find(c=>c.id===card.dataset.id),true,true)};
$('prev').onclick=()=>next(-1);$('next').onclick=()=>next(1);
$('toggle').onclick=film.onclick=$('center').onclick=toggle;
$('restart').onclick=()=>{film.currentTime=0;play()};
$('speed').onchange=()=>{film.playbackRate=Number($('speed').value);$('speedText').textContent=film.playbackRate+'×'};
$('seek').onpointerdown=()=>{playingBeforeSeek=!film.paused;film.pause()};
$('seek').oninput=()=>{selected.pinned=null;seekAt(Number($('seek').value)/10000)};
function seekAt(ratio){
  if(film.readyState){film.currentTime=ratio*film.duration;refresh()}
  else{pending=ratio;film.preload='metadata';film.load()}
};
$('seek').onchange=()=>{if(playingBeforeSeek)play();playingBeforeSeek=false};
film.onloadedmetadata=()=>{if(pending!==null){film.currentTime=pending*film.duration;pending=null}film.playbackRate=Number($('speed').value);refresh()};
for(const evt of ['play','pause','timeupdate','seeked','ended'])film.addEventListener(evt,refresh);
film.onerror=()=>notice('Could not load this recording. Check the media folder.');
$('full').onclick=fullscreen;
$('help').onclick=explainMethod;$('details').onclick=breakdown;
$('dismiss').onclick=()=>$('dialog').close();
$('dialog').onclick=e=>{if(e.target!==$('dialog'))return;const r=$('dialog').getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)$('dialog').close()};
$('share').onclick=async()=>{
 const url=location.href.split('#')[0]+'#'+selected.id;
 try{await navigator.clipboard.writeText(url);notice('Link copied')}catch{window.prompt('Copy this matchup link',url)}
};
document.addEventListener('keydown',e=>{
 if(!$('counters').hidden||$('dialog').open||/INPUT|SELECT|TEXTAREA|BUTTON|A/.test(e.target.tagName)||e.ctrlKey||e.altKey||e.metaKey)return;
 if(e.code==='Space'){e.preventDefault();toggle()}
 if(e.code==='KeyF')fullscreen();
 if(['ArrowLeft','ArrowRight'].includes(e.code)){e.preventDefault();film.currentTime=Math.max(0,film.currentTime+(e.code==='ArrowLeft'?-2:2))}
});
function route(scroll){
  if(/^#counters(?:\/|$)/.test(location.hash))openCounters(false);
  else pick(all.find(c=>c.id===location.hash.slice(1))||all[0],false,scroll,false);
}
window.onpopstate=()=>route(true);
$('footer').textContent='Light vs Dark v'+db.version+'  ·  '+fmt(battles.length*db.seeds*2)+' battle trials · '+builds.length+' build orders';
$('version').textContent='Game v'+db.version;
route(false);
