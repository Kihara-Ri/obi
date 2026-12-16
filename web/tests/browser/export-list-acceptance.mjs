// 导出清单：手机上从库存页导出唱片一览、从委托卡片导出一位客户的委托清单，都得到能打开的 PDF。
// 委托数据在浏览器测试响应里注入（固定样本没有委托）：一张到货、一张在路上、一张还在找；
// 被委托占用的两张不应出现在库存清单里。页脚说明填一次两种清单都用（随改随存）。每页 JPEG 另存到截图目录，方便人眼看排版。
import assert from 'node:assert/strict';
import {mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {chromium, devices} from 'playwright';
import {collapseFrames, fastFail, reportFailure, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const output = process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp/obi-listing-browser';
mkdirSync(output, {recursive: true});

/** 保存 PDF，检查文件结构，返回页数；每页的 JPEG 另存出来 */
function keepPdf(bytes, name) {
  const text = Buffer.from(bytes).toString('latin1');
  assert.ok(text.startsWith('%PDF-1.4') && text.trimEnd().endsWith('%%EOF'), `${name} 不是完整的 PDF`);
  const xref = Number(/startxref\n(\d+)/u.exec(text)[1]);
  assert.equal(text.slice(xref, xref + 4), 'xref', `${name} 的 xref 偏移不对`);
  const pages = (text.match(/\/Type \/Page /gu) || []).length;
  // 每页一张 2160 像素宽的整页图（放大看也清楚），封面和实物照片另作高清图叠在上面（2026-12-08 用户：图片要尽可能清楚）
  const pageImages = (text.match(/\/Width 2160 \/Height 3834 /gu) || []).length;
  assert.equal(pageImages, pages, `${name} 的整页图分辨率不对`);
  writeFileSync(join(output, `${name}.pdf`), bytes);
  let at = 0, n = 0, extra = 0;
  while ((at = text.indexOf('\xFF\xD8\xFF', at)) >= 0) {
    const end = text.indexOf('\xFF\xD9\nendstream', at);
    if (/\/Width 2160 /u.test(text.slice(text.lastIndexOf(' obj', at), at))) writeFileSync(join(output, `${name}-${++n}.jpg`), bytes.subarray(at, end + 2));
    else extra++;
    at = end;
  }
  assert.equal(n, pages, `${name} 的页数与整页图数不一致`);
  assert.ok(extra > 0, `${name} 里没有叠加的封面高清图`);
  return pages;
}

const browser = await chromium.launch();
try {
  const page = await fastFail(await browser.newContext({
    ...devices['iPhone 13'], viewport: {width: 390, height: 844}, acceptDownloads: true,
  })).newPage();
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  let held = [], domestic = 0;
  await page.route(/\/api\/state(\?|$)/u, async route => {
    const response = await route.fetch();
    const state = await response.json();
    if (!state.settings) return route.fulfill({response, json: state});
    if (Array.isArray(state.records)) {   // 整份状态才挑委托占用的两张；增量同步带的 settings 也要补上委托，否则会被冲掉
      const home = state.records.filter(r => r.status === 'domestic'), away = state.records.filter(r => r.status !== 'domestic'
        && ['overseas', 'transit'].includes(r.status));
      assert.ok(home.length >= 2 && away.length >= 1, '固定样本里要有国内和海外 / 在途的副本');
      held = [home[0].id, away[0].id];
      domestic = home.length - 1;
    }
    const item = (id, title, extra) => ({id, artist: 'Sample', title, requirement: '', note: '', ...extra});
    state.settings['reservations-v1'] = {revision: 1, mine: [], people: [{id: 'p1', name: '小林', note: '', createdAt: '2026-12-01',
      orders: [{id: 'o1', createdAt: '2026-12-01', due: '', deposit: '', note: '', items: [
        item('i1', 'Ready', {status: 'found', recordId: held[0], deposit: '20'}),
        item('i2', 'Coming', {status: 'found', recordId: held[1]}),
        item('i3', 'Wanted', {status: 'wanted', deposit: '30'}),
      ]}]}]};
    await route.fulfill({response, json: state});
  });

  // 库存清单
  await page.goto(base + '/#domestic');
  await page.getByRole('button', {name: '导出唱片一览（PDF）'}).tap();
  const drawer = page.getByRole('dialog', {name: '导出唱片一览'});
  await settle(page, ['.export-form']);
  const ready = await drawer.locator('.export-sections .is-ready b').textContent();
  assert.equal(Number(ready), domestic, '库存清单的国内现货应去掉被委托占用的那张');
  // 关掉「显示售价」时，利润一行平滑收起；再打开
  const frames = await collapseFrames(page, '.export-profit', () => drawer.getByRole('switch', {name: '显示售价'}).tap());
  assert.ok(frames[0] > frames[1] && frames[1] > frames[2], `利润一行没有平滑收起 ${frames}`);
  await drawer.getByRole('switch', {name: '显示售价'}).tap();
  await settle(page, ['.export-form']);
  // 利润改了不导出也记住
  await page.route('**/api/rate?*', route => {
    const date = new URL(route.request().url()).searchParams.get('date');
    return route.fulfill({json: {requestedDate: date, quoteDate: date, rate: '4.50', status: 'exact'}});
  });
  const profit = drawer.locator('.export-profit');
  await profit.getByRole('button', {name: '円'}).tap();
  await profit.locator('#export-profit').fill('1500');
  await profit.getByText('≈ 68 元', {exact: true}).waitFor();
  assert.equal(await page.evaluate(() => localStorage.getItem('album-list-profit')), '68');
  assert.equal(await profit.locator('#export-profit').inputValue(), '1500');
  assert.equal(await page.locator('dialog[open]').count(), 0);
  await profit.getByRole('button', {name: '元'}).tap();
  await page.unroute('**/api/rate?*');
  await drawer.locator('#export-profit').fill('60');
  assert.equal(await page.evaluate(() => localStorage.getItem('album-list-profit')), '60', '利润没有随改随存');
  // 页脚说明：随改随存，委托清单打开时还在
  await drawer.getByRole('textbox', {name: '页脚说明（每页底部）'}).fill('微信 obi-sample，价格本月有效');
  assert.equal(await page.evaluate(() => localStorage.getItem('album-list-footer')), '微信 obi-sample，价格本月有效', '页脚说明没有记住');
  // 个别专辑手动定价：展开「调整个别价格」改第一张，导出时存到专辑上
  await drawer.getByText('调整个别价格').tap();
  const first = drawer.locator('.export-prices li').first();
  const title = await first.locator('strong').textContent();
  await first.locator('input').fill('999');
  await assert.doesNotReject(drawer.getByText('1 张手动定价').waitFor());
  await settle(page, ['.export-prices']);
  await page.screenshot({path: join(output, 'export-drawer.png')});
  const [stock] = await Promise.all([page.waitForEvent('download', {timeout: 60000}),
    drawer.getByRole('button', {name: '导出 PDF'}).tap()]);
  assert.match(stock.suggestedFilename(), /^唱片一览-\d{4}-\d{2}-\d{2}\.pdf$/u);
  const stockPages = keepPdf(readFileSync(await stock.path()), 'stock-list');
  assert.ok(stockPages >= 1);
  await drawer.waitFor({state: 'detached'});
  const saved = await page.evaluate(async () => (await (await fetch('/api/state')).json()).records.filter(r => r.askPrice));
  assert.deepEqual(saved.map(r => [r.title, r.askPrice]), [[title, '999.00']], '手动定价没有存到专辑上');

  // 委托清单：合计只算两张已找到的，扣掉这两张的定金 20
  await page.goto(base + '/#reserve');
  await page.getByRole('tab', {name: /^委托/u}).or(page.getByRole('button', {name: /^委托/u})).first().tap();
  await page.getByRole('button', {name: '导出 小林 的委托清单'}).tap();
  const orderDrawer = page.getByRole('dialog', {name: '导出 小林 的委托'});
  await settle(page, ['.export-form']);
  assert.equal(await orderDrawer.getByRole('textbox', {name: '页脚说明（每页底部）'}).inputValue(), '微信 obi-sample，价格本月有效');
  const totals = await orderDrawer.locator('.export-totals').innerText();
  assert.match(totals, /合计 \d 张/u);
  assert.match(totals, /已付定金\s*−¥20/u);
  assert.match(totals, /还需支付/u);
  const [order] = await Promise.all([page.waitForEvent('download', {timeout: 60000}),
    orderDrawer.getByRole('button', {name: '导出 PDF'}).tap()]);
  assert.match(order.suggestedFilename(), /^小林-委托清单-\d{4}-\d{2}-\d{2}\.pdf$/u);
  keepPdf(readFileSync(await order.path()), 'order-list');
  // 手机上生成太久、点按过期时 iOS 拒绝打开分享面板（NotAllowedError，2026-12-08 用户实际导出时报错）：
  // 不报错，按钮换成「分享 PDF」，再点一下就分享这份已生成的文件
  await page.evaluate(() => {
    const w = /** @type {any} */ (window);
    w.__shared = [];
    navigator.canShare = () => true;
    navigator.share = async data => {
      if (!w.__shared.length && !w.__denied) { w.__denied = true; throw new DOMException('denied', 'NotAllowedError'); }
      w.__shared.push(data.files[0].name);
      w.__keys = Object.keys(data);
    };
  });
  await page.getByRole('button', {name: '导出 小林 的委托清单'}).tap();
  await settle(page, ['.export-form']);
  await orderDrawer.getByRole('button', {name: '导出 PDF'}).tap();
  await orderDrawer.getByRole('button', {name: '分享 PDF'}).waitFor({timeout: 60000});
  assert.equal(await orderDrawer.getByRole('alert').count(), 0, '点按过期不应显示错误');
  await orderDrawer.getByRole('button', {name: '分享 PDF'}).tap();
  await orderDrawer.waitFor({state: 'detached'});
  const shared = await page.evaluate(() => /** @type {any} */ (window).__shared);
  assert.equal(shared.length, 1);
  // 只分享文件，不带标题文字，否则 iOS 存到「文件」时会多出一个「文本」文件（2026-12-08 用户）
  assert.deepEqual(await page.evaluate(() => /** @type {any} */ (window).__keys), ['files']);
  assert.match(shared[0], /^小林-委托清单-/u);
  assert.deepEqual(errors, []);
  console.log(`库存清单 ${stockPages} 页、委托清单导出通过，页面图在 ${output}`);
} catch (error) {
  await reportFailure(browser, output, 'export-list');
  throw error;
} finally {
  await browser.close();
}
