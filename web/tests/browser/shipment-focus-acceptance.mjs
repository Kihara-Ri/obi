// Opening a shipment from a particular copy must preserve the exact copy, even in a crowded batch.
import assert from 'node:assert/strict';
import {chromium} from 'playwright';
import {fastFail, reportFailure, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const browser = await chromium.launch({headless: true});
const out = process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp';
try {
  for (const reducedMotion of ['no-preference', 'reduce']) {
    const context = fastFail(await browser.newContext({viewport: {width: 390, height: 550},
      isMobile: true, hasTouch: true, reducedMotion}));
    const page = await context.newPage();
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    const state = await (await context.request.get(base + '/api/state')).json();
    const batch = state.shipments.find(s => s.status === 'transit' && s.items.length >= 3);
    assert.ok(batch, 'fixed sample must include a multi-disc shipment');
    const target = state.records.find(r => r.id === batch.items.at(-1).recordId);
    assert.ok(target, 'fixed sample contains the last copy in the batch');
    await page.goto(base + '/#transit');
    const batchCard = page.locator('.shipment-card[data-id="' + batch.id + '"]');
    await batchCard.getByRole('button', {name: /^展开/}).click();
    await batchCard.locator('.album-summary[data-id="' + target.id + '"]').getByRole('button', {name: target.title, exact: true}).click();
    await page.getByRole('button', {name: /^流转记录/}).click();
    const history = page.locator('.drawer-page:not(.is-covered):not(.is-leaving)');
    await history.getByRole('button', {name: /海外发出/}).click();
    const top = page.locator('.drawer-page:not(.is-covered):not(.is-leaving)');
    const marker = top.locator('[data-shipment-focus="true"]');
    await marker.waitFor();
    assert.equal(await marker.locator('.album-summary').getAttribute('data-id'), target.id);
    assert.equal(await marker.getByText('当前唱片', {exact: true}).count(), 1);
    assert.equal(await top.locator('.shipment-items .album-summary').count(), batch.items.length);
    // Do not use Playwright scrollIntoView on the target: only the actual app can bring it into view.
    await page.waitForFunction(() => {
      const row = document.querySelector('.drawer-page:not(.is-covered):not(.is-leaving) [data-shipment-focus="true"]');
      const body = row?.closest('.drawer-body');
      if (!row || !body || !row.classList.contains('is-located')) return false;
      const b = body.getBoundingClientRect(), r = row.getBoundingClientRect();
      return r.top >= b.top - 3 && r.bottom <= b.bottom + 3 && body.scrollTop > 0;
    });
    await settle(page, ['.drawer-page:not(.is-covered) [data-shipment-focus="true"]'], {timeout: 8000});
    await page.screenshot({path: out + '/shipment-focus-' + reducedMotion + '.png'});
    await page.getByRole('button', {name: '返回流转记录'}).click();
    await page.locator('.drawer-page:not(.is-covered):not(.is-leaving)').getByRole('button', {name: /海外发出/}).waitFor();
    assert.equal(errors.length, 0, errors.join('\n'));
    await context.close();
  }
  console.log('运输批次：目标副本精确定位、动画、减少动态效果、保留整批与一次返回通过');
} catch (e) {
  await reportFailure(browser, out, 'shipment-focus');
  throw e;
} finally { await browser.close(); }
