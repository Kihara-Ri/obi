// 在内存中构建真实 AppProvider，检查无关字段不会唤醒其它订阅组。
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {chromium} from 'playwright';
import {build} from 'vite';
import {fastFail} from './acceptance-kit.mjs';

const bundle = await build({
  configFile: false, logLevel: 'error',
  root: fileURLToPath(new URL('../../', import.meta.url)),
  build: {write: false, rollupOptions: {
    input: fileURLToPath(new URL('context-probe.ts', import.meta.url)), output: {format: 'iife'},
  }},
});
const browser = await chromium.launch();
try {
  const context = fastFail(await browser.newContext());
  const page = await context.newPage();
  await page.route('http://127.0.0.1/probe.js', route => route.fulfill({
    contentType: 'application/javascript', body: bundle.output[0].code,
  }));
  await page.addScriptTag({url: 'http://127.0.0.1/probe.js'});
  assert.deepEqual(await page.evaluate(() => window.snapshots), [
    [1,1,1,1,1,1], [1,2,1,1,1,1], [1,2,1,1,1,1], [1,2,1,1,2,1],
    [1,2,1,2,2,1], [1,2,1,2,2,2], [1,2,2,2,2,2], [2,2,2,2,2,2],
  ]);
  console.log('六组订阅仅在各自字段变化时收到通知');
} finally {
  await browser.close();
}
