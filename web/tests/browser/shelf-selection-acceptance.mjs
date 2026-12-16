// 固定样本跨搜索勾选，核对全选范围、计数与打包明细。
import assert from 'node:assert/strict';
import {chromium, devices} from 'playwright';
import {fastFail, reportFailure, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const output = process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp/obi-listing-browser';
const browser = await chromium.launch();
try {
  for (const mobile of [true, false]) {
    const context = fastFail(await browser.newContext(mobile ? devices['iPhone 13'] : {reducedMotion: 'reduce'}));
    const page = await context.newPage();
    const errors = [];
    page.on('pageerror', e => errors.push(e.message));
    page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
    await page.goto(base + '/#overseas');
    const search = page.getByLabel('搜索专辑', {exact: true});
    const count = page.locator(mobile ? '.bulk-top strong' : '.bulkbar-head strong');
    const all = page.locator(mobile ? '.bulk-top button:last-child' : '.select-all input');
    const check = page.locator(mobile ? '.card .select-lead' : '.card .card-check');
    const filter = async text => {
      await search.fill(text);
      await settle(page, ['.bulkbar', '.bulk-top', '.card']);
    };
    await search.waitFor();
    if (mobile) await page.locator('.mobile-select-toggle').tap();
    await filter('Spiderland');
    await check.click();
    await filter('pink');
    assert.equal(await count.textContent(), '已选 1 张');
    assert.equal(mobile ? await all.textContent() === '全不选' : await all.isChecked(), false);
    await all.click();
    assert.equal(await count.textContent(), '已选 2 张');
    await all.click();
    assert.equal(await count.textContent(), '已选 1 张');
    await check.click();
    await filter('no-such-album-000');
    assert.ok(await all.isDisabled());
    assert.equal(await count.textContent(), '已选 2 张');
    await filter('');
    assert.equal(await page.locator('.card:has(input:checked)').count(), 2);
    await filter('pink');
    const join = !mobile;
    await page.locator('.bulkbar-actions button').filter({hasText: join ? '加入已有包裹' : '打包运输'}).click();
    const lines = page.locator((join ? '#ship-join-form' : '#ship-form') + ' .sale-album strong');
    await lines.first().waitFor();
    assert.deepEqual(await lines.allTextContents(), ['Spiderland', 'The Dark Side of the Moon']);
    assert.deepEqual(errors, []);
    await context.close();
  }
  console.log('跨搜索多选、全选范围和包裹明细通过');
} catch (error) {
  await reportFailure(browser, output, 'shelf-selection');
  throw error;
} finally {
  await browser.close();
}
