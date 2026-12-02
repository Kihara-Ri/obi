// 固定样本在手机列表和卡片视图中验收录入顺序及切换过渡。
import assert from 'node:assert/strict';
import {chromium, devices} from 'playwright';
import {fastFail, reportFailure, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const output = process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp/obi-listing-browser';
const {records} = await (await fetch(base + '/api/state')).json();
const domestic = records.filter(r => r.status === 'domestic');
const overseas = records.filter(r => r.status === 'overseas');
const expected = domestic.map(r => r.id).reverse();
const inPurchaseOrder = (list, oldest = false) => {
  const days = [...new Set(list.map(r => r.date).filter(Boolean))].sort();
  if (!oldest) days.reverse();
  return [...days, ''].flatMap(day => list.filter(r => r.date === day).reverse().map(r => r.id));
};
const selector = '.shelf-page article.card[data-id]';
const browser = await chromium.launch();

try {
  const context = fastFail(await browser.newContext({...devices['iPhone 13'], viewport: {width: 390, height: 844}}));
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  page.on('console', message => {if (message.type() === 'error') errors.push(message.text());});
  await page.goto(base + '/#domestic');
  const sort = page.getByRole('combobox', {name: /^排序方式/u});
  const cards = page.locator(selector);
  const order = () => cards.evaluateAll(items => items.map(item => item.dataset.id));
  const stable = () => settle(page, [selector, '.shelf-page .tl-label', '.dd-btn']);
  const pick = async label => {
    await sort.tap();
    const option = page.getByRole('option', {name: label, exact: true});
    await option.waitFor();
    await settle(page, ['.dd-list']);
    // 直接点浮层里的可见坐标，避免 Playwright 在点按前主动把选项所在页面滚走。
    const {x, y, width, height} = await option.boundingBox();
    await page.touchscreen.tap(x + width / 2, y + height / 2);
  };
  await sort.waitFor();
  const purchaseOrder = inPurchaseOrder(domestic);
  assert.ok(domestic.some((record, index) => record.date && domestic.slice(index + 1)
    .some(other => other.date === record.date && other.title !== record.title)), '固定样本包含同日录入的不同专辑');
  assert.deepEqual(await order(), purchaseOrder, '最近买入时同日最后录入的副本在前');
  await stable();

  await page.evaluate(() => {
    const animate = HTMLElement.prototype.animate;
    window.shelfSortMoves = [];
    HTMLElement.prototype.animate = function (frames, options) {
      const animation = animate.call(this, frames, options);
      if (this.matches('article.card[data-id]') && frames[0].transform?.startsWith('translate(')) {
        animation.pause();
        window.shelfSortMoves.push(animation);
      }
      return animation;
    };
  });

  const checkMotion = async () => {
    const frames = await page.evaluate(() => {
      const moves = window.shelfSortMoves.splice(0);
      const samples = moves.map(animation => {
        const {target} = animation.effect;
        const {duration} = animation.effect.getTiming();
        return [0, duration / 2, duration].map(ms => {
          animation.currentTime = ms;
          const {x, y, width, height} = target.getBoundingClientRect();
          return [x, y, width, height];
        });
      });
      moves.forEach(move => move.finish());
      return samples;
    });
    assert.ok(frames.some(([start, middle, end]) => start.some((value, i) =>
      middle[i] > Math.min(value, end[i]) && middle[i] < Math.max(value, end[i]))),
    '切换排序时，至少一张结果卡片经过起点与终点之间的实际位置或尺寸');
    await stable();
  };

  await pick('最近录入');
  assert.deepEqual(await order(), expected);
  assert.equal(await page.locator('.shelf-page:not(.flip-ghost) .tl-group').count(), 0);
  await checkMotion();
  const first = await cards.first().boundingBox();
  assert.ok(first.y >= 0 && first.y + first.height <= 844, '选择排序后能看到新的第一张专辑');
  await page.screenshot({path: `${output}/shelf-recently-added-mobile.png`});
  await pick('最近买入');
  assert.deepEqual(await order(), purchaseOrder);
  await checkMotion();

  await page.getByRole('button', {name: '卡片视图'}).tap();
  await stable();
  await pick('最近录入');
  assert.deepEqual(await order(), expected);
  await checkMotion();
  await pick('最近买入');
  await checkMotion();
  await pick('最早买入');
  assert.deepEqual(await order(), inPurchaseOrder(domestic, true), '最早买入时同日最后录入的副本仍在前');
  await checkMotion();
  await pick('最近买入');
  assert.deepEqual(await order(), purchaseOrder);
  await checkMotion();
  await page.emulateMedia({reducedMotion: 'reduce'});
  await pick('最近录入');
  assert.deepEqual(await order(), expected);
  assert.equal(await page.evaluate(() => window.shelfSortMoves.length), 0);

  await page.getByRole('textbox', {name: '搜索专辑'}).fill('Pink Floyd');
  assert.deepEqual(await order(), domestic.filter(r => r.artist === 'Pink Floyd').reverse().map(r => r.id));
  await page.getByRole('button', {name: '清除搜索', exact: true}).tap();

  const location = page.getByRole('navigation', {name: '库存地区'});
  await location.getByRole('link', {name: /^海外/u}).tap();
  await page.waitForURL('**/#overseas');
  await page.waitForFunction(id => document.querySelector('.shelf-page article.card[data-id]')?.dataset.id === id,
    overseas.at(-1).id);
  assert.deepEqual(await order(), overseas.map(r => r.id).reverse());
  const latestPurchase = overseas.reduce((latest, record) => record.date > latest.date ? record : latest);
  assert.ok(overseas.at(-1).date < latestPurchase.date, '后录入的样本具有更早的购买日期');
  await pick('最近买入');
  assert.equal((await order())[0], latestPurchase.id);
  assert.deepEqual(await order(), inPurchaseOrder(overseas));
  assert.deepEqual(errors, []);
} catch (error) {
  await reportFailure(browser, output, 'shelf-sort');
  throw error;
} finally {
  await browser.close();
}
console.log('库存同日顺序、录入倒序、搜索及列表与卡片的双向过渡通过');
