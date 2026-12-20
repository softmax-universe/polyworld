## Use the upstream shot mode without changing its shaders, simulation or camera.
## Compile in tmp/poseidon so the checkout provides Vite and Puppeteer.
when not defined(js):
  {.error: "Build with nim js -d:nodejs -o:tmp/poseidon/reference.mjs".}
{.emit: """
import { launch } from 'puppeteer-core'
import { createServer } from 'vite'
import { mkdirSync, writeFileSync } from 'node:fs'
const out = process.cwd() + '/tmp/livetest/'
mkdirSync(out,{recursive:true})
process.chdir('tmp/poseidon')
const server = await createServer({logLevel:'error',server:{host:'127.0.0.1',port:5399,strictPort:true,hmr:false},
  plugins:[{name:'read-frame',enforce:'pre',transform(code,id){
    if(id.endsWith('/src/main.js'))return code.replace('renderer.setAnimationLoop(null);',
      'window.shotPNG=renderer.domElement.toDataURL();renderer.setAnimationLoop(null);')
  }}]})
let browser
try {
  await server.listen()
  browser = await launch({channel:'chrome',headless:true,args:['--enable-gpu','--force-color-profile=srgb']})
  for (const [preset,sky,palette] of [['swell','midday',1],['sun','golden',1],
       ['deck','golden',0],['aerial','midday',0],['under','midday',1]]) {
    if(process.argv.length>2 && !process.argv.slice(2).includes(preset))continue
    const page=await browser.newPage()
    page.on('pageerror',e=>console.error(e.message))
    await page.setViewport({width:1600,height:900,deviceScaleFactor:1})
    const query=new URLSearchParams({shot:'1',preset,t:preset==='under'?'4':'8',step:'0.04',p:JSON.stringify({sky,palette})})
    await page.goto('http://127.0.0.1:5399/?'+query)
    await page.waitForFunction(()=>window.__shotReady || document.querySelector('#err')?.textContent.trim(),{timeout:120000})
    if(!await page.evaluate(()=>window.__shotReady))throw Error(await page.$eval('#err',e=>e.innerText))
    const data = await page.evaluate(()=>window.shotPNG)
    if(!data || data.length<50000)throw Error('Empty WebGPU frame')
    writeFileSync(out+'chrome-'+preset+'.png',Buffer.from(data.split(',')[1],'base64'))
    console.log('Chrome WebGPU',preset,sky,palette)
    await page.close()
  }
} finally { await browser?.close(); await server.close() }
""".}
