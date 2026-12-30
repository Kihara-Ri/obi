// CDP 提供真实 CSS env 安全区；在合成详情页测试通知与交互内容无相交。
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {mkdirSync} from 'node:fs';
import {join} from 'node:path';
import {chromium, devices} from 'playwright';
import {build} from 'vite';
import {fastFail} from './acceptance-kit.mjs';

const bundle = await build({
  configFile: false, logLevel: 'error',
  root: fileURLToPath(new URL('../../', import.meta.url)),
  build: {write: false, rollupOptions: {
    input: fileURLToPath(new URL('notice-probe.tsx', import.meta.url)), output: {format: 'iife'},
  }},
});
const js = bundle.output.find(x => x.type === 'chunk').code;
const shots = process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp/obi-island-shots';
mkdirSync(shots, {recursive: true});
const browser = await chromium.launch();
try {
  const cases = [
    {width:390,height:844,top:59,theme:'dark',motion:'no-preference',undo:true,text:'编辑专辑 · Sample Album with a deliberately very long title'},
    {width:402,height:874,top:62,theme:'light',motion:'reduce',undo:true,text:'新增 · Sample Album'},
    {width:320,height:720,top:59,theme:'dark',motion:'reduce',undo:false,text:'副本资料已变化，请重新打开清单核对。'},
    {width:402,height:874,top:62,theme:'light',motion:'no-preference',undo:false,text:'已同步'},
  ];
  for (const [index, {width,height,top,theme,motion,undo,text}] of cases.entries()) {
    const context = fastFail(await browser.newContext({...devices['iPhone 13'], viewport: {width,height}, colorScheme:theme, reducedMotion:motion}));
    const page = await context.newPage();
    const cdp = await context.newCDPSession(page);
    await page.setContent('<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><body><header><button id="back">返回</button><strong>专辑详情</strong><button id="more">更多</button></header><main><div id="art"></div><strong>示例专辑</strong></main></body>');
    await page.addStyleTag({content:`
      body{margin:0;padding-top:env(safe-area-inset-top);background:var(--bg);color:var(--text)}
      header{box-sizing:border-box;display:flex;align-items:center;justify-content:space-between;height:52px;padding:0 16px}
      header button{box-sizing:border-box;width:44px;height:44px;border-radius:50%;padding:0}
      main{display:flex;gap:12px;align-items:center;padding:12px 16px}
      #art{width:86px;height:86px;border-radius:9px;background:var(--accent)}
    `});
    await cdp.send('Emulation.setSafeAreaInsetsOverride', {insets:{top,bottom:34,left:0,right:0}});
    await page.evaluate(({theme,undo,text})=>{
      document.documentElement.dataset.theme=theme;
      document.body.dataset.notice=new URLSearchParams({text,...undo?{undo:'1'}:{warn:'1'}}).toString();
      document.querySelector('#back').addEventListener('click',()=>document.body.dataset.back='1');
      document.querySelector('#more').addEventListener('click',()=>document.body.dataset.more='1');
    },{theme,undo,text});
    await page.addScriptTag({content: js});
    const toast = page.locator('#toast.island');
    await toast.waitFor();
    // 全程不占状态栏、不侵入下方封面，展开暂时覆盖页头。
    const left = await page.locator('#back').boundingBox(), right = await page.locator('#more').boundingBox(), art = await page.locator('#art').boundingBox();
    for (let i=0;i<5;i++) {
      const box = await toast.boundingBox();
      assert.ok(box.y>=top && box.y+box.height<=art.y, `通知遮挡交互内容：${JSON.stringify(box)}`);
      await page.waitForTimeout(100);
    }
    const box = await toast.boundingBox();
    assert.equal(Math.round(box.y), top + 4);
    assert.equal(Math.round(box.height),60);
    assert.equal(Math.round(box.width),width - 22); assert.equal(Math.round(box.x),11);
    assert.equal(await toast.getAttribute('aria-label'),text);
    if (motion==='reduce') assert.ok(['toast-fade','none'].includes(await toast.evaluate(el=>getComputedStyle(el).animationName)));
    await page.screenshot({path:join(shots,`notice-wide-${index}-${width}-${theme}.png`)});
    if (undo) {
      const action=toast.getByRole('button',{name:'撤销'});
      assert.equal(Math.round((await action.boundingBox()).height),44);
      assert.ok((await toast.locator('.toast-track').boundingBox()).width>=20);
      await action.tap();
      assert.equal(await page.locator('body').getAttribute('data-undone'),'true');
    } else await toast.tap();
    await toast.waitFor({state:'detached'});
    assert.deepEqual(await page.locator('#back').boundingBox(), left);
    assert.deepEqual(await page.locator('#more').boundingBox(), right);
    assert.deepEqual(await page.locator('#art').boundingBox(), art);
    await page.locator('#back').tap(); await page.locator('#more').tap();
    assert.equal(await page.locator('body').getAttribute('data-back'),'1');
    assert.equal(await page.locator('body').getAttribute('data-more'),'1');
    await context.close();
  }
  console.log('深浅主题、窄屏、长文、动画/减少动态效果、侧边按钮、封面、撤销和关闭均通过');
} finally {
  await browser.close();
}
