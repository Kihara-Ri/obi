// 委托条目点圆圈（2026-12-08 用户：打勾直接变成已经找到，不弹任何要填写的信息，之后再在界面里扫码填信息）：
// 手机视口下点圆圈不开任何抽屉，条目变成已找到、行里写「待入库」；点开条目有「扫码入库」卡片，
// 库里有同名的那张就列出来，选中后关联上。委托通过接口真实建一条（不注入），关联结果从服务端读回来核对。
import assert from 'node:assert/strict';
import {mkdirSync} from 'node:fs';
import {join} from 'node:path';
import {chromium, devices} from 'playwright';
import {fastFail, reportFailure, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const output = process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp/obi-listing-browser';
mkdirSync(output, {recursive: true});

const browser = await chromium.launch();
try {
  const page = await fastFail(await browser.newContext({...devices['iPhone 13'], viewport: {width: 390, height: 844}})).newPage();
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  const t0 = Date.now(), pend = new Map();
  page.on('request', r => pend.set(r, Date.now() - t0));
  page.on('requestfinished', r => { const d = Date.now() - t0 - pend.get(r); if (d > 1500) console.log('SLOW', d, r.url()); pend.delete(r); });
  page.on('requestfailed', r => { console.log('FAILED', Date.now() - t0 - pend.get(r), r.url(), r.failure()?.errorText); pend.delete(r); });
  globalThis.__dump = () => console.log('PENDING\n' + [...pend].map(([r, t]) => `  ${Date.now() - t0 - t}ms ${r.method()} ${r.url()}`).join('\n'));
  await page.goto(base + '/#reserve');
  // 用库里一张国内、没上架的专辑的名字建委托，扫码入库时它应列在「库里已有」
  const pick = await page.evaluate(async () => {
    const state = await (await fetch('/api/state')).json();
    const r = state.records.find(x => x.status === 'domestic' && !x.listed && x.title);
    const revision = state.settings['reservations-v1']?.revision ?? 0;
    const res = await fetch('/api/reservations', {method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify({
      action: 'new_order', expectedRevision: revision, customer: {name: '阿圆'}, order: {due: '', deposit: ''},
      items: [{title: r.title, artist: r.artist}]})});
    if (!res.ok) throw new Error(await res.text());
    return {id: r.id, title: r.title};
  });
  await page.reload();
  await page.waitForTimeout(8000); globalThis.__dump();
  await page.getByRole('tab', {name: /^委托/u}).or(page.getByRole('button', {name: /^委托/u})).first().tap();
  await settle(page, ['.reserve-card']);
  const row = page.locator('.reserve-item', {hasText: pick.title}).first();
  // 进页面后的第一次打勾：勾选圈立即变实心（不等服务端），整列不能从切换标签时半路的位置斜着飞回来
  // （2026-12-08 用户：第一次进委托页第一次打勾，整列往右错开）
  await row.getByRole('button', {name: '找到了'}).tap();
  await row.locator('.reserve-found.is-on').waitFor({timeout: 300});
  const sideways = await page.evaluate(() => [...document.querySelectorAll('.reserve-item')].flatMap(el => el.getAnimations())
    .map(a => String(/** @type {any} */ (a.effect).getKeyframes()[0]?.transform ?? '')).filter(t => /translate\((?!0px)/u.test(t)));
  assert.deepEqual(sideways, [], '第一次打勾时条目不应横向移动');
  await page.getByText('已记为找到').waitFor();
  assert.equal(await page.getByRole('dialog').count(), 0, '点圆圈不应打开任何抽屉');
  assert.match(await row.innerText(), /待入库/u);
  await page.waitForTimeout(400);
  await page.screenshot({path: join(output, 'reserve-found-row.png')});
  // 再点一次实心圆圈：退回待找，提示里撤销又回到找到（2026-12-08 用户：点了找到无法在原处取消）
  await row.locator('.reserve-found.is-on').tap();
  await page.getByText('已退回待找').waitFor();
  await row.locator('.reserve-found:not(.is-on)').waitFor();
  assert.doesNotMatch(await row.innerText(), /待入库/u);
  await page.getByRole('button', {name: '撤销'}).tap();
  await row.locator('.reserve-found.is-on').waitFor();
  assert.match(await row.innerText(), /待入库/u);

  // 之后点开这张：扫码入库 → 库里已有同名的那张（预选）→ 记为已找到
  await row.locator('.reserve-item-main').tap();
  const form = page.getByRole('dialog', {name: '预定的专辑'});
  await form.locator('.reserve-unlinked-card').waitFor();
  await settle(page, ['#reserve-item-form']);
  await page.screenshot({path: join(output, 'reserve-unlinked-card.png')});
  await form.getByRole('button', {name: /扫码入库/u}).tap();
  const chooser = page.getByRole('dialog', {name: '找到了'});
  await chooser.getByRole('radio', {checked: true}).waitFor();
  await chooser.getByRole('button', {name: '记为已找到'}).tap();
  await chooser.waitFor({state: 'detached'});
  const linked = await page.evaluate(async () => {
    const doc = (await (await fetch('/api/state')).json()).settings['reservations-v1'];
    const person = doc.people.find(p => p.name === '阿圆');
    return person.orders[0].items[0];
  });
  assert.deepEqual([linked.status, linked.recordId], ['found', pick.id], '扫码入库没有关联上库里那张');
  await settle(page, ['.reserve-card']);
  assert.doesNotMatch(await row.innerText(), /待入库/u);
  assert.deepEqual(errors, []);
  console.log(`委托点圆圈直接记为找到、之后扫码入库关联通过，截图在 ${output}`);
} catch (error) {
  await reportFailure(browser, output, 'reserve-found');
  throw error;
} finally {
  await browser.close();
}
