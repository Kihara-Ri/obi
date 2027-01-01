// 点开专辑时封面飞进抽屉（2026-12-08 用户：委托、售出中等要和库存一样）：手机视口下从委托条目、
// 售出中 / 交易记录的专辑行点开，都应出现飞行中的封面替身，飞完大封面露出来。
// 委托条目抽屉里「艺人 专辑名 CD」一键复制，剪贴板内容要对、整块点亮；已找到的绿圈在封面内侧。委托数据在测试响应里注入（固定样本没有委托）。
import assert from 'node:assert/strict';
import {mkdirSync} from 'node:fs';
import {join} from 'node:path';
import {chromium, devices} from 'playwright';
import {fastFail, reportFailure, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const output = process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp/obi-listing-browser';
mkdirSync(output, {recursive: true});

/** 点下去之后：body 上出现飞行替身，抽屉里的大封面先藏着，飞完替身消失、大封面可见 */
async function expectFlight(page, tap, big, shot) {
  const seen = page.waitForFunction(() => [...document.body.children].some(n => n.tagName === 'IMG' && n.hasAttribute('data-no-reveal')),
    null, {timeout: 3000, polling: 'raf'});
  await tap();
  await seen;
  if (shot) await page.screenshot({path: join(output, shot)});
  await page.waitForFunction(() => ![...document.body.children].some(n => n.tagName === 'IMG' && n.hasAttribute('data-no-reveal')), null, {timeout: 3000});
  assert.equal(await page.locator(big).first().evaluate(el => getComputedStyle(el).visibility), 'visible', `${big} 飞完没有露出来`);
}

const browser = await chromium.launch();
try {
  const context = fastFail(await browser.newContext({...devices['iPhone 13'], viewport: {width: 390, height: 844}}));
  await context.grantPermissions(['clipboard-read', 'clipboard-write'], {origin: base});
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  let held = '', deliveredGross = 0;
  await page.route(/\/api\/state(\?|$)/u, async route => {
    const response = await route.fetch();
    const state = await response.json();
    if (!state.settings) return route.fulfill({response, json: state});
    if (Array.isArray(state.records)) held = state.records.find(r => r.status === 'domestic' && r.cover)?.id ?? '';
    // 售出中第一笔当作委托交付，先收了 20 定金（成交价仍是全价）
    const sold = Array.isArray(state.sales) ? state.sales.find(x => x.status === 'shipping') : null;
    if (sold) { sold.reservation = {personId: 'p1', name: '小林', deposit: '20.00'}; deliveredGross = Number(sold.gross); }
    const item = (id, title, extra) => ({id, artist: 'Sample Band', title, requirement: '', note: '', ...extra});
    state.settings['reservations-v1'] = {revision: 1, mine: [], people: [{id: 'p1', name: '小林', note: '', createdAt: '2026-12-01',
      orders: [{id: 'o1', createdAt: '2026-12-01', due: '', deposit: '15', note: '', items: [
        item('i1', 'Wanted Album', {status: 'wanted', deposit: '30', cover: '/icon-192.png'}),
        item('i2', 'Found', {status: 'found', recordId: held}),
      ]}]}]};
    await route.fulfill({response, json: state});
  });

  // 委托：点条目，封面飞进「预定的专辑」
  await page.goto(base + '/#reserve');
  await settle(page, ['.reserve-card']);
  // 进度数字算已找到的（含已交付）；定金合计含旧版整次定金，并单独注明那一笔
  assert.equal(await page.locator('.reserve-order[data-id="o1"] .reserve-counts .waiting b').innerText(), '1');
  assert.match(await page.locator('.reserve-order[data-id="o1"] .reserve-money').innerText(), /定金 ¥45(\.00)?　含整次定金 ¥15/u);
  await expectFlight(page, () => page.locator('.reserve-item[data-id="i1"] .reserve-item-main').tap(), '#panel .reserve-head-cover', 'cover-fly-reserve.png');
  const drawer = page.getByRole('dialog', {name: '预定的专辑'});
  await drawer.getByRole('button', {name: '复制检索词：Sample Band Wanted Album CD'}).tap();
  assert.equal(await page.evaluate(() => navigator.clipboard.readText()), 'Sample Band Wanted Album CD');
  // 复制后整块点亮：框带 is-done、读屏播报「已复制」；圆钮里只有图标
  await drawer.locator('.reserve-copy-query.is-done').waitFor();
  assert.equal(await drawer.getByRole('status').innerText(), '已复制');
  assert.equal((await drawer.locator('.reserve-copy-act').innerText()).trim(), '');
  await page.waitForTimeout(250);
  await page.screenshot({path: join(output, 'reserve-copy-lit.png')});
  await drawer.getByRole('button', {name: '复制艺人'}).tap();
  assert.equal(await page.evaluate(() => navigator.clipboard.readText()), 'Sample Band');
  await settle(page, ['#panel']);
  await page.screenshot({path: join(output, 'reserve-item-copy.png')});
  await drawer.getByRole('button', {name: '取消'}).tap();
  await drawer.waitFor({state: 'detached'});
  // 还有待找时「已找到」是收起的一行，点开才列出
  await page.locator('.reserve-order[data-id="o1"] .reserve-fold', {hasText: '已找到'}).tap();
  await settle(page, ['.reserve-card']);
  // 已找到的条目：头部换成库里那一份，封面同样飞
  await expectFlight(page, () => page.locator('.reserve-item[data-id="i2"] .reserve-item-main').tap(), '#panel .reserve-head-cover');
  // 已找到的绿圈画在封面内侧（框外阴影在 iOS 飞入后常常只重画一部分）
  assert.match(await page.locator('#panel .reserve-item-head.is-found .reserve-head-cover').evaluate(el => getComputedStyle(el, '::after').boxShadow), /inset/u);
  await page.screenshot({path: join(output, 'reserve-found-ring.png')});
  await page.getByRole('dialog', {name: '预定的专辑'}).getByRole('button', {name: '取消'}).tap();

  // 售出中 / 交易记录：整单卡片里的专辑行
  let checked = 0;
  for (const hash of ['shipping', 'trades']) {
    await page.goto(`${base}/#${hash}`);
    await settle(page, ['main']);
    if (hash === 'shipping') {   // 委托交付那笔写已收定金和还需收多少，统计里写含已收定金
      const rest = Math.max(0, deliveredGross - 20).toLocaleString('zh-CN', {maximumFractionDigits: 0});
      assert.match(await page.locator('.sale-deposit').first().innerText(), new RegExp(`已收定金 ¥20(\\.00)?，还需收 ¥${rest}(\\.00)?`, 'u'));
      assert.match(await page.locator('.sale-summary-note').innerText(), /含已收定金 ¥20/u);
      await page.screenshot({path: join(output, 'shipping-deposit.png')});
    }
    const row = page.locator('.album-summary .album-cover-button').first();
    if (!await row.count() || !await page.locator('.album-summary').first().locator('img.cover').count()) continue;
    await expectFlight(page, () => row.tap(), '#panel .big');
    await page.locator('#panel [data-action=close]').first().tap();
    await page.getByRole('dialog', {name: '专辑详情'}).waitFor({state: 'detached'});
    checked++;
  }
  assert.ok(checked >= 1, '固定样本里售出中 / 交易记录至少要有一张带封面的专辑');
  assert.deepEqual(errors, []);
  console.log(`委托条目与 ${checked} 个交易页的封面飞入、检索词复制通过，截图在 ${output}`);
} catch (error) {
  await reportFailure(browser, output, 'cover-fly');
  throw error;
} finally {
  await browser.close();
}
