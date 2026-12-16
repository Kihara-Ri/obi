// Capture the same shelf states against a local preview_samples.py instance only.
import {createRequire} from 'node:module'
import {mkdirSync} from 'node:fs'
import {join} from 'node:path'
const {chromium}=createRequire(new URL('../../web/package.json',import.meta.url))('playwright')
const [, , port, output]=process.argv
if(!/^\d+$/.test(port)||!output)throw Error('Usage: node ios/Design/capture.mjs PORT OUTPUT')
const origin='http://127.0.0.1:'+port
mkdirSync(output,{recursive:true})
const browser=await chromium.launch({channel:'chrome',headless:true})
try{
  for(const colorScheme of ['dark','light']){
    const p=await browser.newPage({viewport:{width:402,height:778},colorScheme,isMobile:true,hasTouch:true})
    p.setDefaultTimeout(8000)
    const errors=[]
    p.on('pageerror',e=>errors.push(e.message))
    p.on('console',m=>{if(m.type()==='error')errors.push(m.text())})
    await p.route('**/*',r=>new URL(r.request().url()).origin===origin?r.continue():r.abort())
    async function shot(name){
      await p.waitForFunction(()=>document.getAnimations().every(a=>a.playState!=='running'||a.effect?.getTiming().iterations===Infinity))
      await p.evaluate(()=>document.fonts.ready)
      await p.screenshot({path:join(output,colorScheme+'-'+name+'.png')})
    }
    await p.goto(origin+'/#domestic')
    await p.waitForSelector('.shelf-list .album-title')
    await p.waitForFunction(()=>[...document.querySelectorAll('.album-cover img')].filter(e=>e.getBoundingClientRect().top<innerHeight).every(e=>e.complete && e.naturalWidth))
    const click=async s=>{await p.locator(s).first().click();await p.waitForTimeout(450)}
    await shot('home')
    await click('.mobile-select-toggle')
    await shot('multi')
    await click('.bulk-top button')
    await click('.view-seg button:last-child')
    await shot('cards')
    await click('.filter-seg button:nth-of-type(2)')
    await shot('listed')
    await p.close()
    if(errors.length)throw Error(errors.join('\n'))
  }
}finally{await browser.close()}
