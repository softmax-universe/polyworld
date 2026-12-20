## Optional reference capture for compare_nifty_station. Compile with Nim JS
## into the upstream checkout so we use its locked Vite and Playwright modules.
## The Vite transform fixes the clock, starts the original events and reads the
## canvas before presentation. The checkout and WebGPU passes stay intact.
when not defined(js):
  {.error: "Compile this capture with nim js -d:nodejs. See examples/nifty_tokyo/README.md".}

const
  Frames = 12
  Delta = 0.016

{.emit: """
import { chromium } from 'playwright-core'
import { createServer } from 'vite'
import { mkdirSync, writeFileSync } from 'node:fs'
const frames=`Frames`
const delta=`Delta`
const out=process.cwd()+'/tmp/livetest/'
mkdirSync(out,{recursive:true})
process.chdir('tmp/tokyo_browser')
const server=await createServer({
  logLevel:'error',
  server:{host:'127.0.0.1',port:5398,strictPort:true,hmr:false},
  plugins:[{
    name:'reference-clock', enforce:'pre',
    transform(code,id){
      if(!id.endsWith('/src/main.ts'))return
      const clock='const dt=Math.max(0,Math.min((now-prev)*.001,.072))'
      const schedule='perf.end(now)\n    requestAnimationFrame(frame)'
      const source=code.replaceAll('\r','')
      if(!source.includes(clock)||!source.includes(schedule))
        throw Error('Unknown upstream main.ts. Check the pinned revision.')
      const start='let prev=performance.now(),elapsed=0,dustTime=0'
      if(!source.includes(start))throw Error('Unknown station clock')
      return source.replace(start,[
        start,
        "const shot=params.get('year')",
        "const limit=shot==='wave'?98:shot==='eclipse'?320:shot==='sky'?440:"+frames,
        "if(shot==='wave') transit.travel()",
        "if(shot==='eclipse'||shot==='sky'){transit.seconds=0;transit.impactZ=walk.z;transit.manual=shot==='eclipse'}"
      ].join('\n')).replace(clock,'const dt='+delta).replace(schedule,[
        'perf.end(now)',
        'if(elapsed < (limit-.5)*dt) requestAnimationFrame(frame)',
        'else {',
        '  globalThis.png=canvas.toDataURL()',
        '  globalThis.reference={elapsed,fov:camera.fov,aspect:camera.aspect,',
        '    eye:camera.position.toArray(),view:camera.matrixWorldInverse.toArray(),',
        '    size:[canvas.width,canvas.height]}',
        '}'
      ].join('\n'))
    }
  }]
})
let browser
try {
  await server.listen()
  browser=await chromium.launch({channel:'chrome',headless:true,
    args:['--enable-gpu','--force-color-profile=srgb']})
  const shots=process.argv.slice(2)
  for(const year of shots.length?shots:['2026','2126','wave','eclipse','sky']){
    if(!['2026','2126','wave','eclipse','sky'].includes(year)) throw Error('Unknown shot')
    const page=await browser.newPage({
      locale:'ja-JP',viewport:{width:1600,height:900},deviceScaleFactor:1})
    page.on('pageerror',e=>console.error(e.message))
    await page.goto('http://127.0.0.1:5398/?year='+year)
    await page.waitForFunction(()=>globalThis.reference||document.querySelector('#loading.failed'),
      null,{timeout:120000})
    const info=await page.evaluate(()=>globalThis.reference)
    if(!info)throw Error(await page.locator('#loading').innerText())
    const png=await page.evaluate(()=>globalThis.png)
    writeFileSync(out+'browser'+year+'.png',Buffer.from(png.split(',')[1],'base64'))
    writeFileSync(out+'browser'+year+'.json',JSON.stringify(info))
    console.log('Captured',year,info.size,info.elapsed)
    await page.close()
  }
} finally {
  await browser?.close()
  await server.close()
}
""".}
