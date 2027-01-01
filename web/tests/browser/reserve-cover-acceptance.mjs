// 固定样本的同一张图模拟 CAA 缩略图和迟到的大图。实测手机的开合几何、编辑与勾选隔离。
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
const caa = 'https://coverartarchive.org/release-group/00000000-0000-0000-0000-000000000016';
const other = caa.replace(/16$/u, '17');
// 同时测封面、信息、行尾操作和被推开的下一行，避免只放大图片而没有真正改变排版。
async function frames(row, opening) {
  const values = await row.evaluate(el => {
    const art = el.querySelector('.reserve-cover,.reserve-head-cover');
    const title = el.querySelector('.reserve-head-text,.reserve-item-text');
    const all = el.getAnimations({subtree:true}).filter(a => a.effect.getTiming().duration === 340);
    const start = art.getBoundingClientRect().width;
    el.querySelector('button[aria-expanded]').click();
    const moves = el.getAnimations({subtree:true}).filter(a => !all.includes(a) && a.effect.getTiming().duration === 340);
    const read = () => {
      const box = art.getBoundingClientRect(), text = title.getBoundingClientRect();
      return {beside: text.left - box.right, width: box.width, height: el.getBoundingClientRect().height, gap: text.top - box.bottom,
        check: el.querySelector('.reserve-found')?.getBoundingClientRect().top, next: el.nextElementSibling?.getBoundingClientRect().top};
    };
    const samples = [0,.05,.1,.2,.3,.4,.5,.6,.7,.8,.9,.95,.999].map(f => {
      for (const a of moves) a.currentTime = f * 340;
      return read();
    });
    for (const a of moves) a.finish();
    return {start, samples: [samples[0], samples[6], samples.at(-1)], overlaps: samples.filter(v => v.gap < -1 && v.beside < -1), end: read()};
  });
  assert.deepEqual(values.overlaps, []);
  const [a,m,b] = opening ? values.samples : [...values.samples].reverse();
  assert.ok(Math.abs(values.start - values.samples[0].width) < 1, JSON.stringify(values));
  assert.ok(a.width < m.width && m.width < b.width && b.width > 240, JSON.stringify(values));
  assert.ok(a.height < m.height && m.height < b.height && a.gap < 0 && b.gap > 0, JSON.stringify(values));
  if (a.check) assert.ok(a.check < m.check && m.check < b.check && a.next < m.next && m.next < b.next);
  assert.ok(Math.abs(values.end.width - values.samples[2].width) < 1);
  return values.samples.map(s => Math.round(s.width));
}

try {
  const context = fastFail(await browser.newContext({...devices['iPhone 13'], viewport: {width: 390, height: 844},
    serviceWorkers: 'block'}));
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  page.on('console', e => { if (e.type() === 'error') errors.push(e.text()); });
  const state = await (await context.request.get(base + '/api/state')).json();
  const [a, b, c] = state.records.filter(r => r.status === 'domestic' && r.cover);
  const bytes = await (await context.request.get(base + a.cover)).body();
  const item = (id, record, extra) => ({id, title: record.title, artist: record.artist, note: '', requirement: '',
    status: 'wanted', ...extra});
  state.settings['reservations-v1'] = {revision: 1, mine: [item('mine1', b, {cover: b.cover})],
    people: [{id: 'p', name: '样本', note: '', createdAt: '2026-12-01', orders: [
      {id: 'o', createdAt: '2026-12-01', due: '', deposit: '', note: '', items: [
        item('i1', a, {source: 'musicbrainz', albumId: caa.split('/').at(-1)}),
        item('i2', b, {status: 'found', recordId: b.id}),
        item('i3', a, {}), item('i4', a, {source: 'musicbrainz', albumId: other.split('/').at(-1)})]}]}]};
  await page.route(/\/api\/state(\?|$)/u, r => r.fulfill({json: state}));
  let resolveFull;
  const gate = new Promise(resolve => { resolveFull = resolve; });
  let fullRequests = 0;
  await page.route(caa + '/front-*', async route => {
    if (route.request().url().endsWith('500')) {
      fullRequests += 1;
      await gate;
    }
    await route.fulfill({contentType: 'image/jpeg', body: bytes});
  });
  await page.route(other + '/front-*', route => route.fulfill({
    contentType: 'image/jpeg', body: route.request().url().endsWith('500') ? 'bad' : bytes,
  }));
  await page.goto(base + '/#wanted');
  const mine = page.locator('.reserve-mine button[aria-expanded]').first();
  await mine.locator('.is-ready').waitFor();
  await settle(page, ['.reserve-mine']);
  await mine.press('Enter');
  const [before, after] = await mine.evaluate(button => {
    const art = button.parentElement;
    const zoom = art.getAnimations()[0];
    zoom.pause();
    zoom.currentTime = 165;
    const before = art.getBoundingClientRect().width;
    button.click();
    const reverse = art.getAnimations()[0];
    reverse.currentTime = 0;
    return [before, art.getBoundingClientRect().width];
  });
  assert.ok(Math.abs(before - after) < 1 && before > 52 && before < 350, JSON.stringify({before, after}));
  assert.equal(await mine.getAttribute('aria-expanded'), 'false');
  await page.goto(base + '/#reserve');
  const row = page.locator('.reserve-item[data-id="i1"]');
  const open = row.locator('.reserve-cover button');
  await open.locator('img.is-ready').waitFor();
  await settle(page, ['.reserve-list']);
  assert.equal(await page.locator('[data-id="i2"] .reserve-cover img').getAttribute('src'), b.cover);
  assert.equal(await page.locator('[data-id="i3"] .reserve-cover button').count(), 0);
  assert.equal(await page.locator('[data-id="i3"] .cover-fallback').count(), 1);
  await page.screenshot({path: join(output, 'reserve-cover-list.png')});
  assert.equal(await row.evaluate(el => el.offsetHeight), 72); // 分隔线在艺人标头上，不算进这一行
  const opening = await frames(row,true);
  assert.deepEqual([opening[0], opening[2]], [52, 330]);
  await settle(page,['.reserve-list']);
  assert.equal(await page.locator('#lightbox,#panel:visible').count(), 0);
  assert.equal(await row.locator('.reserve-found.is-on').count(), 0);
  const image = open.locator('img');
  assert.equal(await image.getAttribute('src'), caa + '/front-250');
  const same = await image.elementHandle();
  resolveFull();
  await open.locator('img[src$="front-500"]').waitFor();
  assert.ok(await same.evaluate(el => el.isConnected && el.naturalWidth > 0));
  await page.screenshot({path: join(output, 'reserve-cover-open.png')});
  const closing = await frames(row,false);
  await row.locator('.reserve-item-main').tap();
  await settle(page, ['#panel .reserve-head-cover']);
  const editor = page.getByRole('dialog', {name: '预定的专辑'});
  await frames(editor.locator('.reserve-item-head'),true);
  await editor.locator('img[src$="front-500"]').waitFor();
  await page.screenshot({path: join(output, 'reserve-editor-inline.png')});
  await frames(editor.locator('.reserve-item-head'),false);
  assert.ok(fullRequests >= 1);
  assert.equal(await page.locator('#lightbox').count(),0);
  await editor.getByRole('button', {name: '取消'}).tap();
  await editor.waitFor({state: 'detached'});
  await page.locator('.reserve-order-head').first().tap();
  await settle(page, ['#reserve-order-form .reserve-picked-row']);
  const deposit = page.locator('.reserve-deposits .reserve-picked-row').first();
  const amount = deposit.locator('input').first();
  await amount.fill('95');
  await amount.blur();
  await frames(deposit, true);
  await frames(deposit, false);
  assert.equal(Number(await amount.inputValue()), 95);
  page.once("dialog", dialog => dialog.accept());
  await page.locator('#reserve-order-form').getByRole('button', {name: '取消'}).tap();
  await page.locator('#reserve-order-form').waitFor({state: 'detached'});
  const fallback = page.locator('[data-id="i4"] .reserve-cover button');
  await fallback.tap();
  await settle(page, ['[data-id="i4"]']);
  assert.equal(await fallback.locator('img').getAttribute('src'), other + '/front-250');
  await fallback.tap();
  await settle(page, ['[data-id="i4"]']);
  await page.emulateMedia({reducedMotion:'reduce'});
  await page.setViewportSize({width:320,height:690});
  await open.tap();
  assert.equal(await open.getAttribute('aria-expanded'),'true');
  assert.equal(await row.evaluate(el => el.getAnimations({subtree:true}).length),0);
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth === innerWidth));
  await open.tap();
  await page.setViewportSize({width:1024,height:800});
  await settle(page,['.reserve-list']);
  assert.equal(await open.evaluate(el => el.getBoundingClientRect().width),64);
  await open.click();
  assert.equal(await open.evaluate(el => el.getBoundingClientRect().width),420);
  await open.click();
  // 在已展开时失去最后一个图源，也能收回占位。
  await page.locator('.reserve-fold', {hasText: '已找到'}).click();   // 还有待找时它是收起的
  await settle(page, ['.reserve-list']);
  const lost = page.locator('[data-id="i2"] .reserve-cover');
  await lost.locator('button').click();
  await lost.locator('img').dispatchEvent('error');
  await lost.locator('button .cover-fallback').waitFor();
  await lost.locator('button').click();
  assert.equal(await lost.locator('button').count(), 0);
  assert.equal(await lost.evaluate(el => el.getBoundingClientRect().width), 64);
  // 搜索仍按所在列表翻页，点封面不会选中专辑。
  await page.route('**/api/catalog/search', route => route.fulfill({json: {albums: [a, c].map(r =>
    ({...r, source: 'discogs', kind: 'album'}))}}));
  await page.route('**/api/catalog/artists', route => route.fulfill({json: {artists: [], exact: null}}));
  await page.locator('.reserve-add').first().click();
  const search = page.locator('#panel input[name="reserve-search"]');
  await search.fill(a.title);
  await search.press('Enter');
  const results = page.locator('.reserve-hits .cover-zoom');
  await results.first().locator('.is-ready').waitFor();
  await results.first().click();
  await page.getByText('1 / 2', {exact: true}).waitFor();
  await page.keyboard.press('ArrowRight');
  await page.getByText('2 / 2', {exact: true}).waitFor();
  await page.keyboard.press('Escape');
  await page.locator('#lightbox').waitFor({state: 'detached'});
  assert.equal(await page.locator('.reserve-hit.is-picked').count(), 0);
  await results.first().locator('xpath=..').locator('.reserve-check').click();
  const picked = page.locator('.reserve-picked-row').first();
  await picked.locator('img.is-ready').waitFor();
  await picked.locator('.reserve-cover button').click();
  assert.ok(await picked.evaluate(el => el.querySelector('.reserve-item-text').getBoundingClientRect().top >=
    el.querySelector('.reserve-cover').getBoundingClientRect().bottom));
  assert.equal(await page.locator('#lightbox').count(),0);
  assert.deepEqual(errors, []);
  console.log('委托与想要原地展开、高清失败、键盘反向、编辑和减少动态效果通过', {opening, closing, before, after});
} catch (error) {
  await reportFailure(browser, output, 'reserve-cover');
  throw error;
} finally {
  await browser.close();
}
