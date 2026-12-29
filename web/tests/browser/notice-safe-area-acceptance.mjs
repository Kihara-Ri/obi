// 用 CDP 提供真实 CSS env(safe-area-inset-top)，测量通知位置及撤销操作。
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
  for (const [width, height, top] of [[390,844,59], [402,874,62]]) {
    const context = fastFail(await browser.newContext({...devices['iPhone 13'], viewport: {width,height}}));
    const page = await context.newPage();
    const cdp = await context.newCDPSession(page);
    await page.setContent('<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><body></body>');
    await cdp.send('Emulation.setSafeAreaInsetsOverride', {insets: {top,bottom:34,left:0,right:0}});
    await page.addScriptTag({content: js});
    const toast = page.locator('#toast.island');
    await toast.waitFor();
    // 从展开首帧到稳定帧，每一帧都不能侵入系统信息所在区域。
    for (let i=0; i<7; i++) {
      const box = await toast.boundingBox();
      assert.ok(box.y >= top, `通知 y=${box.y} 侵入安全区 ${top}`);
      await page.waitForTimeout(100);
    }
    assert.equal(Math.round((await toast.boundingBox()).y), top + 4);
    for (const part of ['.toast-ico','.toast-lead','.toast-text','.toast-action']) {
      assert.ok((await toast.locator(part).boundingBox()).y >= top);
    }
    await page.screenshot({path:join(shots,`notice-safe-area-${width}.png`)});
    await toast.getByRole('button',{name:'撤销'}).tap();
    await toast.waitFor({state:'detached'});
    assert.equal(await page.locator('body').getAttribute('data-undone'),'true');
    await context.close();
  }
  console.log('59/62px 安全区、展开动画、撤销和收回均通过');
} finally {
  await browser.close();
}
