'use strict';
const buildNames = {
  TownHallBuilding:'Town Hall', FarmBuilding:'Farm', BarracksBuilding:'Barracks',
  LumberMillBuilding:'Lumber Mill', TowerBuilding:'Tower', StablesBuilding:'Stables',
  BlacksmithBuilding:'Blacksmith', ChurchBuilding:'Church', GuardTowerUpgrade:'Guard Tower',
  CannonTowerUpgrade:'Cannon Tower', PeonUnit:'Peon', SoldierUnit:'Soldier', ArcherUnit:'Archer',
  KnightUnit:'Rider', CatapultUnit:'Catapult', MageUnit:'Warlock', ClericUnit:'Necrolyte',
  SummonUnit:'Daemon', SpiderUnit:'Spider', FleshBindResearch:'Flesh Bind',
  SpidersResearch:'Summon Spiders', DaemonResearch:'Summon Daemon',
  DaemonSpell:'Summon Daemon', SpidersSpell:'Summon Spiders'
};
function stamp(ticks){
  const tenths=Math.round(10*ticks/db.tickRate);
  return time(tenths/10)+'.'+tenths%10;
}
function prepareBuild(c){
  const workers=new Map(), buildings=new Map(), counts={};
  const peon=id=>{
    if(!workers.has(id))workers.set(id,workers.size+1);
    return 'P'+workers.get(id);
  };
  const countUp=kind=>counts[kind]=(counts[kind]||0)+1;
  // Keep peon numbers stable for all assignments, including workers who return to mining.
  c.events.filter(e=>e.tick===0&&e.worker).map(e=>e.worker).sort((a,b)=>a-b).forEach(peon);
  c.steps=c.events.map((e,index)=>{
    const name=buildNames[e.item]||e.item;
    const at=e.x===undefined?'':' · '+e.x+', '+e.y;
    let text,more='',done=false;
    switch(e.kind){
      case 'start': text='Start with a Town Hall and '+e.startingWorkers+' peons'; break;
      case 'scout': text=peon(e.worker)+' · Scout for wood';more=at;break;
      case 'gather': text=peon(e.worker)+' · '+(e.item==='gold'?'Mine gold':'Chop wood');more=at;break;
      case 'train':
        text='Train '+name+(e.job?' → '+e.job:'');
        more=' · '+(buildings.get(e.entity)||'Town Hall');break;
      case 'build': text=peon(e.worker)+' · Build '+name;more=at;break;
      case 'built': {
        const serial=countUp(e.item);
        const label=name+(c.events.filter(v=>v.kind==='built'&&v.item===e.item).length>1?' '+serial:'');
        buildings.set(e.entity,label); text=label+' complete';more=at;done=true;break;
      }
      case 'trained': text=(e.item==='PeonUnit'?peon(e.entity)+' · Peon':name+' '+countUp(e.item))+' ready';done=true;break;
      case 'research': text='Research '+name;more=' · '+buildings.get(e.entity);break;
      case 'researched': text=name+' researched';done=true;break;
      case 'upgrade': text='Upgrade '+buildings.get(e.entity)+' to '+name;break;
      case 'upgraded': text=buildings.get(e.entity)+' ready · '+name;done=true;break;
      case 'move': text='Move '+name+' to '+e.x+', '+e.y;break;
      case 'cast': text='Cast '+name+(e.count>1?' ×'+e.count:'');break;
      case 'summoned': text=name+' '+countUp(e.item)+' summoned';done=true;break;
      default: text=e.kind+' · '+name;
    }
    return {...e,text,more,done,index};
  });
  c.commands=[];
  for(const e of c.steps){
    if(e.done||e.kind==='start')continue;
    const prev=c.commands.at(-1);
    if((e.kind==='scout'||e.kind==='gather')&&prev&&e.kind===prev.kind&&e.item===prev.item&&e.tick===prev.tick){
      prev.text=prev.text.replace(' · ', ', '+peon(e.worker)+' · ');
    }else c.commands.push({...e});
  }
  c.commands.push({...c.steps.at(-1),text:'Goal reached · '+c.title,more:'',done:true,index:c.steps.length});
  const start=c.steps.filter(e=>e.tick===0&&(e.kind==='gather'||e.kind==='scout'));
  const mines=start.filter(e=>e.item==='gold').length;
  c.split=mines+' gold · '+(start.length-mines)+' wood';
  c.text=[c.id,c.title,c.steps.map(s=>s.text).join(' ')].join(' ').toLowerCase();
}
function buildGoal(c){
  if(c.id==='build-mixed')return 'Train the army and research Flesh Bind';
  if(c.id.includes('towers'))return 'Finish both tower upgrades';
  if(c.id==='build-spiders')return 'Keep 8 summoned Spiders alive at once';
  if(c.id==='build-daemon')return 'Summon a Daemon';
  return 'Finish training '+c.title;
}
function buildCard(c){
  return '<span class="cardtitle buildName">'+c.title+'</span><span class="buildMeta">'+
    '<strong>'+stamp(c.ticks)+'</strong> in game <span>'+c.halls+' Town Hall'+(c.halls===1?'':'s')+'</span></span>'+
    '<span class="cardGoal">'+icon('target')+'Peons · '+c.split+'</span>';
}
function jumpStep(index){
  const c=selected,e=c.shown[index];
  film.pause();c.pinned=index;
  const frame=c.frames.findIndex(f=>f[0]>=e.tick);
  seekAt((Math.max(frame,0)+0.1)/c.frames.length);
  highlightStep(e.tick,index);
}
function showSteps(c){
  c.shown=$('showDone').checked?c.steps:c.commands;
  c.active=-1;c.pinned=null;
  $('stepList').innerHTML=c.shown.map((e,i)=>
    '<button data-line="'+i+'" class="'+(e.done?'finished':'')+'" title="Jump to '+stamp(e.tick)+'">'+
    '<time>'+stamp(e.tick)+'</time><span>'+e.text+'</span>'+icon('play')+'</button>').join('');
  $('stepList').scrollTop=0;
}
function highlightStep(tick,explicit){
  const c=selected;
  const i=explicit??c.shown.findLastIndex(e=>e.tick<=tick);
  if(i<0||i===c.active)return;
  const list=$('stepList'),current=list.children[i];
  list.children[c.active]?.removeAttribute('aria-current');
  current.setAttribute('aria-current','step');
  if(!list.matches(':hover')||i===0){
    list.scrollTop=i===0?0:current.offsetTop-list.clientHeight/3;
  }
  c.active=i;
  const step=c.shown[i];
  $('buildCue').textContent=stamp(step.tick)+'  ·  '+step.text;
}
function buildPlayback(c,frame,showing){
  const [tick,gold,wood,food,capacity]=frame;
  $('liveA').textContent=fmt(gold)+' gold · '+fmt(wood)+' wood';
  $('liveB').textContent=food+'/'+capacity+' food';
  $('speedNote').textContent=time(tick/db.tickRate)+' in game · '+c.speed+'×';
  $('buildCue').hidden=!showing||film.ended;
  if(showing||film.ended)highlightStep(tick,film.paused?c.pinned:null);
}
function renderBuild(c){
  $('context').innerHTML='Build order <i></i> '+stamp(c.ticks)+' in game';
  $('title').textContent=c.title;
  $('title').classList.toggle('long',c.title.length>21);
  const n=parseInt(c.split), rest=db.openings.scenario.startingWorkers-n;
  $('brief').textContent='Send '+n+' peon'+(n===1?'':'s')+' to mine gold'+(rest?' and '+rest+' to find wood':'')+'. Select a step to pause the recording.';
  $('details').innerHTML=icon('data')+'Full timeline'+icon('arrow');
  $('showDone').checked=false;
  showSteps(c);
}
function buildDetails(c){
  const sc=db.openings.scenario;
  modal(c.title+' · '+stamp(c.ticks),'<h3>'+buildGoal(c)+'</h3><p>'+sc.map+' · Seed '+sc.seed+' · Idle opponent. Start with '+sc.startingWorkers+' peons, '+fmt(sc.startingGold)+' gold and '+fmt(sc.startingWood)+' wood. P1, P2 and so on identify individual peons. Coordinates are map tiles. Resources are shown after each event.</p>'+
    '<table class="eventTable"><thead><tr><th>Time</th><th>Action or completion</th><th>Gold</th><th>Wood</th></tr></thead><tbody>'+
    c.steps.map((e,i)=>'<tr class="'+(e.done?'finished':'')+'"><td><button data-event="'+i+'">'+stamp(e.tick)+'</button></td><td>'+e.text+'<small>'+e.more+'</small></td><td>'+fmt(e.gold)+'</td><td>'+fmt(e.wood)+'</td></tr>').join('')+
    '</tbody></table><p>Times use the game clock. Select a time to see that step in the recording.</p>');
  for(const btn of $('body').querySelectorAll('[data-event]'))btn.onclick=()=>{
    $('dialog').close();$('showDone').checked=true;showSteps(c);jumpStep(+btn.dataset.event);
  };
}
