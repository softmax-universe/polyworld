const { chromium } = require(require.resolve("playwright-core", {paths:[process.cwd(), __dirname]}));
const assert = require('node:assert/strict');
const {pathToFileURL} = require("node:url");
const {resolve} = require("node:path");
(async()=>{
const browser = await chromium.launch({channel:'chrome',headless:true});
try{
const page = await browser.newPage({viewport:{width:1440,height:1000}});
page.setDefaultTimeout(5500);
const errors=[];
page.on('requestfailed',r=>{if(!r.failure().errorText.includes("ABORTED")){errors.push(r.url());console.log('Not loaded',r.url(),r.failure())}});
page.on('response',r=>{if(r.status()>=400){errors.push(r.url());console.log('Bad response',r.status(),r.url())}});
page.on('pageerror',e=>{errors.push(e.message);console.log(String(e))});
page.on('console',m=>{if(m.type()==='error')console.log(m.text(),m.location())});
const remote = /^https?:/.test(process.argv[2]||'');
const checkUrl = remote?process.argv[2]:pathToFileURL(resolve(process.argv[2]||'site','index.html')).href;
await page.goto(checkUrl,{timeout:30000});
if(remote)assert.equal(new URL(page.url()).pathname,'/balance/');
await page.waitForSelector('.card',{timeout:5000});
await page.evaluate(()=>document.fonts.ready);
await page.waitForTimeout(450);
for(const width of [390,768,1024,1280,1536,1920]){
 await page.setViewportSize({width,height:950});
 await page.waitForTimeout(90);
 assert(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth),'Overflow at width '+width);
}
await page.setViewportSize({width:1440,height:1000});
assert.equal(await page.locator('.card').count(),48);
await page.locator('#moment').click();
await page.waitForFunction(()=>document.querySelector('video').currentTime>1.0,null,{timeout:4500});
console.log('Jumped to first casualty at',await page.locator('#film').evaluate(v=>v.currentTime));
await page.locator('#toggle').click();
await page.locator('.card').nth(1).hover();
await page.waitForFunction(()=>document.querySelector('.card video')?.currentTime>0.01,null,{timeout:4500});
console.log('Inline playback works');
await page.mouse.move(1,1);
await page.locator('#restart').click();
await page.locator('#toggle').click();
await page.locator('#center').click();
await page.waitForFunction(()=>document.querySelector("video").currentTime>0.4,null,{timeout:4000});
await page.locator('#toggle').click();
assert.equal(await page.locator('video').evaluate(v=>v.paused),true);
await page.locator('#speed').selectOption('0.5');
assert.equal(await page.locator('video').evaluate(v=>v.playbackRate),0.5);
await page.locator('#details').click();
assert.equal(await page.locator('dialog tbody tr').count(),16);
await page.keyboard.press('Escape');
await page.locator('#tabs button').nth(3).click();
assert.equal(await page.locator('.card').count(),12);
await page.locator('#search').fill('daemon');
assert.equal(await page.locator('.card').count(),4);
await page.locator('.card').nth(1).click();
await page.waitForFunction(()=>document.querySelector("video").currentTime>0.45,null,{timeout:4000});
console.log('Playback',page.url(),await page.locator('#title').innerText());
await page.locator('#toggle').click();
await page.locator('#search').fill('nonexistent');
await page.locator('#reset').click();
assert.equal(await page.locator('.card').count(),48);
await page.locator('#sort').selectOption('quick');
await page.locator('#help').click();
assert(await page.locator('#dialog').isVisible());
await page.locator('#dismiss').click();
await page.locator('#status').selectOption('miss');
assert.equal(await page.locator('.card.pass').count(),0);
assert.equal(await page.locator('.card.fail').count(),await page.evaluate(()=>battles.filter(c=>!c.trials[0][6]).length));
await page.locator('#status').selectOption('met');
assert.equal(await page.locator('.card.fail').count(),0);
await page.locator('#status').selectOption('all');
await page.locator('#tabs button').nth(4).click();
assert.equal(await page.locator('.card').count(),10);
await page.locator('#buildsTab').click();
assert.equal(await page.locator('.card').count(),9);
await page.waitForFunction(()=>document.querySelector('#film').readyState>0||!!document.querySelector('#film').poster);
await page.evaluate(()=>window.scrollTo({top:0,behavior:'instant'}));
await page.waitForTimeout(500);
const issues=await page.evaluate(()=>{
 const problems=[];
 for (const c of all){
   pick(c,false,false,false);
   if($('featured').classList.contains('pass')!==c.passed)problems.push('status '+c.id);
   if(!c.build){
     if($('scores').innerHTML.includes('undefined'))problems.push('army '+c.id);
     if(c.trials.length!==16||c.trials[0][0]!==1||c.trials[0][1]!==0||c.passed!==c.trials[0][6])problems.push('trial '+c.id);
   }else{
     if(c.steps.some(s=>(s.text+s.more).includes('undefined'))||c.ticks!==c.frames.at(-1)[0])problems.push('steps '+c.id);
   }
 }
 pick(builds[0],false,false,false);
 return problems;
});
assert.deepEqual(issues,[]);
await page.locator('#showDone').check();
assert.equal(await page.locator('#stepList button').count(),25);
await page.locator('#stepList button').nth(18).click();
await page.waitForFunction(()=>document.querySelector('#film').currentTime>4,null,{timeout:10000});
console.log('Build seek',await page.locator('#film').evaluate(v=>v.currentTime));
await page.locator('#details').click();
assert.equal(await page.locator('#body tbody tr').count(),25);
await page.locator('#body [data-event="23"]').click();
await page.locator('#toggle').click();
await page.waitForFunction(()=>!document.querySelector('#film').paused);
await page.setViewportSize({width:390,height:950});
await page.waitForTimeout(250);
await page.locator('#toggle').click();
await page.locator('#battlesTab').click();
assert.equal(await page.locator('.card').count(),48);
assert.equal(await page.locator('#featured.fail').count(),await page.evaluate(()=>Number(!battles[0].trials[0][6])));
assert.match(await page.locator('#context').textContent(),/29×19/);
assert(await page.evaluate(()=>BATTLES.arenaWidth===29&&BATTLES.arenaHeight===19&&battles.every(c=>
  c.goal==='holdA'?c.a.kind.endsWith('Towers'):c.goal==='winA'&&c.trials.every(t=>t[6]===(t[2]==='A')))));
await page.locator('#countersTab').click();
assert.equal(await page.locator('#featured').isVisible(),false);
assert.equal(await page.locator('#counters [data-unit]').count(),12);
assert.equal(await page.locator('.reserve [data-unit]').count(),3);
assert.equal(await page.locator('#paths g').count(),26);
await page.waitForFunction(()=>[...document.querySelectorAll('#counters img')].every(i=>i.naturalWidth));
for(const width of [320,390,415,630,631,768,1001,1024,1161,1440]){
  await page.setViewportSize({width,height:960});
  await page.waitForTimeout(60);
  assert(await page.evaluate(()=>{
    const map=$('counterMap').getBoundingClientRect();
    return document.documentElement.scrollWidth<=innerWidth&&
      [...document.querySelectorAll('#counterMap button span')].every(el=>{
        const r=el.getBoundingClientRect();
        return r.left>=map.left-1&&r.right<=map.right+1;
      });
  }),'Counter chart overflow at '+width);
}
// Independently check every drawn arrowhead against all wins, including reversed trials.
const chartIssues=await page.evaluate(()=>{
  const bad=[], pair=(a,b)=>[a,b].sort().join('-');
  const armyKey=u=>u.summon?{SpidersSpell:'Spiders',RaiseDeadSpell:'Skeletons',DaemonSpell:'Daemon'}[u.summon]:u.kind;
  const expected=new Map();
  for(const c of BATTLES.cases){
    if(c.group>=4||c.a.healers||c.a.soldiers)continue;
    const a=armyKey(c.a),b=armyKey(c.b),id=pair(a,b);
    if(!expected.has(id))expected.set(id,{tips:new Set(),ids:[]});
    const entry=expected.get(id);entry.ids.push(c.id);
    for(const [winner,target] of [['A',b],['B',a]]){
      if(c.trials.filter(t=>t[2]===winner).length>=c.trials.length*BATTLES.target)entry.tips.add(target);
    }
  }
  for(const id of Array.from(document.querySelectorAll('#paths g'),g=>g.dataset.edge)){
    const g=document.querySelector('[data-edge="'+id+'"]');
    const [a,b]=g.dataset.edge.split('-'),key=pair(a,b),entry=expected.get(key);
    const tips=[...g.querySelectorAll('.tip')];
    if(!entry||tips.length!==entry.tips.size){bad.push(key);continue}
    for(const tip of tips){
      const pt=tip.getBoundingClientRect(),x=pt.left+pt.width/2,y=pt.top+pt.height/2;
      const distance=k=>{
        const r=document.querySelector('[data-unit="'+k+'"]').getBoundingClientRect();
        return Math.hypot(r.left+r.width/2-x,r.top+r.height/2-y);
      };
      if(!entry.tips.delete(distance(a)<distance(b)?a:b))bad.push('direction '+key);
    }
    g.dispatchEvent(new MouseEvent('click',{bubbles:true}));
    const linked=[...document.querySelectorAll('#pairInfo [data-film]')].map(el=>el.dataset.film);
    if(linked.join()!==entry.ids.join())bad.push('recordings '+key);
    expected.delete(key);
  }
  document.querySelector('.paneltabs [data-view="triangle"]').click();
  if(expected.size)bad.push('missing tested pairs');
  return bad;
});
assert.deepEqual(chartIssues,[]);
assert.equal(await page.locator('#paths .strong').count(),3);
assert.equal(await page.locator('[data-edge="Archers-Skeletons"] [data-to="Archers"]').count(),1);
await page.locator('#counters button[data-mode="goals"]').click();
assert.equal(await page.locator('[data-edge="Soldiers-Archers"] .tip').count(),2);
assert.equal(await page.locator('[data-edge="Soldiers-Archers"] .defense').count(),0);
assert.equal(await page.locator('[data-edge="Soldiers-GuardTowers"] .defense').count(),1);
await page.locator('#counters button[data-mode="results"]').click();
await page.locator('.charttools [data-view="missing"]').click();
assert.equal(await page.locator('#pairInfo .duel').count(),40);
const missingKeys=await page.locator('#pairInfo .duel').evaluateAll(nodes=>nodes.map(n=>n.dataset.view));
const drawnKeys=await page.locator('#paths g').evaluateAll(nodes=>nodes.map(n=>n.dataset.edge));
assert.equal(new Set(missingKeys.concat(drawnKeys)).size,66);
const coverage=await page.locator('#counters [data-unit]').evaluateAll(nodes=>nodes.map(n=>[n.dataset.unit,+n.querySelector('em').textContent]));
for(const [unit,count] of coverage)assert.equal(count,missingKeys.filter(key=>key.split('-').includes(unit)).length);
await page.locator('[data-unit="Workers"]').click();
assert.equal(await page.locator('#paths .strong').count(),0);
assert.equal(await page.locator('.gaps button').count(),11);
await page.locator('.gaps button').first().click();
assert.equal(await page.locator('#pairInfo h3').innerText(),'No direct test');
assert.equal(await page.locator('#pairInfo [data-film]').count(),0);
await page.locator('[data-unit="Mages"]').click();
assert.equal(await page.locator('#paths .strong').count(),0);
assert(await page.locator('#pairInfo [data-film]').count()>0);
await page.locator('[data-unit="Soldiers"]').click();
assert.equal(await page.locator('#paths .strong').count(),7);
await page.locator('[data-edge="Soldiers-Archers"]').press('Enter');
assert.equal(await page.locator('#pairInfo [data-film]').count(),2);
await page.locator('#pairInfo .return').click();
await page.locator('[data-edge="Soldiers-Riders"] .shaft').click();
await page.locator('#pairInfo [data-film="soldiers11-riders5-u0"]').click();
await page.waitForFunction(()=>document.querySelector('#film').currentTime>0.05);
assert.equal(await page.locator('#counters').isVisible(),false);
await page.goBack();
await page.waitForSelector('#pairInfo [data-film="soldiers11-riders5-u0"]');
assert(await page.locator('#film').evaluate(v=>v.paused));
await page.reload({timeout:30000});
await page.waitForSelector('#pairInfo [data-film="soldiers11-riders5-u0"]');
await page.setViewportSize({width:390,height:950});
await page.locator('[data-unit="Archers"]').click();
assert.equal(await page.locator('#pairInfo h3').innerText(),'Archers');
await page.locator('#buildsTab').click();
assert.equal(await page.locator('#browse .card').count(),9);
console.log('Counter chart verified for all 66 pairs, both layers, keyboard and playback');
const bad = await page.evaluate(async()=>{const fails=[];for(const c of [...BATTLES.cases,...BATTLES.openings.goals]){
 const v=document.createElement('video');v.muted=true;v.preload='auto';v.src='media/'+c.id+'.mp4';
 await new Promise(done=>{v.onloadeddata=()=>{if(Math.abs(v.duration-c.frames.length/c.fps)>0.05||v.videoWidth!==960)fails.push(c.id);done()};v.onerror=()=>{fails.push(c.id);done()}});
 v.removeAttribute('src');v.load();
}return fails;});
assert.deepEqual(bad,[]);assert.deepEqual(errors,[]);
console.log('All 57 videos loaded and controls passed');
} finally {await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1})
