// 固定样本：库存里勾选已预定的专辑直接交付给客户，带上他在售出中等着一起发的单，再批量移入回收站并批量恢复，预定与定金都不丢。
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
  const context = fastFail(await browser.newContext({...devices['iPhone 13'], viewport: {width: 402, height: 844}, serviceWorkers: 'block'}));
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
  await page.goto(base + '/#domestic');
  const state = () => page.evaluate(() => fetch('/api/state', {cache: 'no-store'}).then(r => r.json()));
  const post = async (path, body) => {
    const [ok, json] = await page.evaluate(([path, body]) => fetch('/api/' + path, {method: 'POST',
      headers: {'Content-Type': 'application/json'}, body: JSON.stringify(body)}).then(async r => [r.ok, await r.json()]), [path, body]);
    assert.ok(ok, JSON.stringify(json));
    return json;
  };
  const doc = async () => (await state()).settings['reservations-v1'] ?? {revision: 0, people: []};
  const act = async (action, body) => post('reservations', {action, expectedRevision: (await doc()).revision, ...body});

  const titles = new Map();
  const stock = (await state()).records.filter(r => r.status === 'domestic' && !r.listed);
  for (const r of stock) titles.set(r.title, (titles.get(r.title) ?? 0) + 1);
  // 同一份样本里，前面的验收可能已把某些副本关联给别的委托
  const linked = new Set((await doc()).people.flatMap(p => (p.orders ?? []).flatMap(o => o.items.map(i => i.recordId))));
  const [a, b, later, free, parked] = stock.filter(r => titles.get(r.title) === 1 && !linked.has(r.id));
  const name = '交付样本客户';
  const made = await act('new_order', {customer: {name}, order: {},
    items: [[a, '20'], [b, '30.50'], [later]].map(([r, deposit]) => ({title: r.title, artist: r.artist, ...(deposit ? {deposit} : {})}))});
  const person = made.people.find(p => p.name === name);
  for (const [i, r] of [a, b, later].entries())
    await act('found', {personId: person.id, itemId: person.orders[0].items[i].id, recordId: r.id});

  // 平台上另卖给他的一单，在「定金与发货」里选了一起发给这位客户，先不发
  const day = await page.evaluate(() => new Date().toLocaleDateString('sv-SE'));
  await post('sales', {ids: [parked.id], prices: {[parked.id]: '50'}, currency: 'CNY', date: day, channel: '闲鱼',
    fees: '0', postage: '0', packing: '0', address: '', orderId: '', note: '', awaitingShip: true, buyer: person.id});
  const waiting = async () => (await state()).sales.find(s => s.status === 'shipping' && s.items[0].recordId === parked.id);
  assert.equal((await waiting()).awaitingShip, true);

  const bar = page.locator('.bulkbar-actions button:visible');
  const search = page.getByLabel('搜索专辑', {exact: true});
  const pick = async records => {
    await page.locator('.mobile-select-toggle').tap();
    for (const r of records) {
      await search.fill(r.title);
      await settle(page, ['.card', '.bulkbar']);
      await page.locator('.card .select-lead').first().tap();
    }
    await search.fill('');
    await settle(page, ['.card', '.bulkbar']);
  };
  const shot = label => page.screenshot({path: join(output, `reserve-${label}.png`)});
  await page.reload();
  await search.waitFor();

  // 混选：预定的交付，没预定的另行售出
  await pick([a, b, free]);
  assert.deepEqual((await bar.allTextContents()).slice(0, 2), ['交付 2 张', '售出 1 张']);
  assert.equal(await page.locator('.bulkbar-actions button.primary').count(), 1);
  await search.fill(free.title);
  await settle(page, ['.card', '.bulkbar']);
  // 按钮从三个变两组：留下的滑到新宽度，新出现的淡入，不跳变
  await page.evaluate(() => {
    const animate = Element.prototype.animate;
    window.actMoves = [];
    Element.prototype.animate = function (frames, timing) {
      if (this.dataset?.act) window.actMoves.push(Object.keys(frames[0]).join());
      return animate.call(this, frames, timing);
    };
  });
  await page.locator('.card .select-lead').first().tap();
  await page.waitForFunction(() => window.actMoves.includes('opacity'));
  await search.fill('');
  await settle(page, ['.card', '.bulkbar']);
  assert.deepEqual(await bar.allTextContents(), ['交付 2 张', '调回海外', '移入回收站']);
  await shot('bulk');
  await bar.first().tap();
  const form = page.locator('#sale-form');
  await form.waitFor();
  await page.getByText(`交付给 ${name}`, {exact: true}).waitFor();
  // 定好定金的按定金成交，不再问价，币种也不给切换
  assert.equal(await form.locator('.paid-price-show:visible').count(), 2);
  assert.equal(await form.locator('.paid-price [inert] input').count(), 2);
  assert.equal(await form.locator('.sale-total').textContent(), '¥50.50');
  await form.getByText('已收定金').scrollIntoViewIfNeeded();
  assert.match(await form.locator('.reserve-deposit').textContent(), /¥50\.50，不用再收款/u);
  assert.equal(await form.getByText('渠道', {exact: true}).count(), 0);
  // 等着合并的那一单自动列出并选好，整包运费按张数分
  const mate = form.getByRole('group', {name: '一起发出'}).getByRole('checkbox');
  assert.equal(await mate.count(), 1);
  assert.equal(await mate.isChecked(), true);
  await form.locator('#f-postage').fill('15');
  await settle(page, ['#sale-form', '.reserve-deposit']);
  await shot('form');
  await form.getByRole('button', {name: '确认售出'}).tap();
  await form.waitFor({state: 'detached'});

  let now = await state();
  const sale = now.sales.find(s => s.status === 'shipping' && s.reservation?.personId === person.id);
  assert.deepEqual([sale.reservation.deposit, sale.gross, sale.channel], ['50.50', '50.50', '私人']);
  assert.deepEqual(new Set(sale.items.map(i => i.recordId)), new Set([a.id, b.id]));
  const sent = await waiting();
  assert.deepEqual([Number(sale.postage), Number(sent.postage)], [10, 5]);
  assert.ok(sale.shipGroup && sale.shipGroup === sent.shipGroup);
  assert.ok(!sent.awaitingShip && sent.shippedDate === day);
  await post('sale-action', {action: 'cancel', id: sent.id});
  const statuses = async () => (await doc()).people.find(p => p.id === person.id).orders[0].items.map(i => i.status);
  assert.deepEqual(await statuses(), ['delivered', 'delivered', 'found']);
  await post('sale-action', {action: 'cancel', id: sale.id});
  assert.deepEqual(await statuses(), ['found', 'found', 'found']);

  // 混着没定定金的：只有它要填，留空不能保存；定好的点一下也能改
  await page.reload();
  await search.waitFor();
  await pick([a, later]);
  await bar.first().tap();
  await form.waitFor();
  const order = (await form.locator('.sale-price-row').allTextContents()).map(t => t.includes(a.title));
  const blank = form.locator(`#f-price-${order.indexOf(false)}`), settled = form.locator(`#f-price-${order.indexOf(true)}`);
  assert.equal(await form.locator('.paid-price').count(), 1);
  assert.equal(await blank.inputValue(), '');
  await settle(page, ['#sale-form']);
  await shot('form-mixed');
  await form.getByRole('button', {name: '确认售出'}).tap();
  assert.equal(await form.count(), 1);
  await blank.fill('80');
  await form.locator('.paid-price-show').tap();
  await page.waitForFunction(id => document.activeElement?.id === id, await settled.getAttribute('id'));
  await settle(page, ['#sale-form', '.paid-price']);
  await settled.fill('100');
  await settle(page, ['.sale-total', '.reserve-deposit']);
  assert.equal(await form.locator('.sale-total').textContent(), '¥180.00');
  assert.match(await form.locator('.reserve-deposit').textContent(), /¥20\.00，还需收 ¥160\.00/u);
  await shot('form-edited');
  await form.getByRole('button', {name: '确认售出'}).tap();
  await form.waitFor({state: 'detached'});
  now = await state();
  const mixed = now.sales.find(s => s.status === 'shipping' && s.reservation?.personId === person.id);
  assert.deepEqual([mixed.reservation.deposit, mixed.gross], ['20.00', '180.00']);
  await post('sale-action', {action: 'cancel', id: mixed.id});

  // 只交付一张已定金的：整张表单没有要填的价格
  await page.reload();
  await search.waitFor();
  await pick([a]);
  await bar.first().tap();
  await form.waitFor();
  await form.locator('.paid-price-show').waitFor();
  assert.equal(await form.locator('.paid-price [inert] #f-gross').inputValue(), '20.00');
  await settle(page, ['#sale-form']);
  await shot('form-single');
  await form.getByRole('button', {name: '确认售出'}).tap();
  await form.waitFor({state: 'detached'});
  const single = (await state()).sales.find(s => s.status === 'shipping' && s.reservation?.personId === person.id);
  assert.deepEqual([single.reservation.deposit, single.gross], ['20.00', '20.00']);
  await post('sale-action', {action: 'cancel', id: single.id});

  // 批量移入回收站，再批量恢复
  await page.reload();
  await search.waitFor();
  await pick([a, b]);
  await bar.filter({hasText: '移入回收站'}).tap();
  await page.waitForFunction(() => !document.querySelector('.bulkbar'));
  await page.goto(base + '/#trash');
  await page.reload();   // 换页动画里旧页还在，重新载入只剩回收站
  await search.waitFor();
  await pick([a, b]);
  await shot('trash');
  await bar.filter({hasText: '恢复专辑'}).tap();
  await page.waitForFunction(() => !document.querySelector('.bulkbar'));
  now = await state();
  assert.deepEqual([a, b].map(r => now.records.find(x => x.id === r.id).status), ['domestic', 'domestic']);
  assert.deepEqual(await statuses(), ['found', 'found', 'found']);

  // 还原样本，后面的验收不受影响
  await act('delete_person', {personId: person.id});
  assert.deepEqual(errors, []);
  console.log('库存勾选交付、定金抵扣、批量移除与恢复通过');
} catch (error) {
  await reportFailure(browser, output, 'reserve-deliver');
  throw error;
} finally {
  await browser.close();
}
