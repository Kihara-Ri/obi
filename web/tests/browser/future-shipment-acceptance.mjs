// 手机固定样本：未来发货、币种切换、在途待折算与编辑回读。
import assert from 'node:assert/strict';
import {chromium, devices} from 'playwright';
import {fastFail, collapseFrames, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const browser = await chromium.launch();
try {
  const page = await fastFail(await browser.newContext(devices['iPhone 13'])).newPage();
  await page.goto(base + '/#overseas');
  await page.locator('.mobile-select-toggle').tap();
  await page.getByLabel('搜索专辑', {exact: true}).fill('Spiderland');
  await settle(page, ['.card']);
  await page.locator('.card .select-lead').click();
  await page.locator('.bulkbar-actions button').filter({hasText: '打包运输'}).click();
  const form = page.locator('#ship-form');
  await form.locator('input[type=date]').fill('2099-01-01');
  await form.locator('#f-ship-cost').fill('2250');
  await form.locator('#f-ship-duty').fill('30.01');
  await form.getByText(/先记日元/).waitFor();
  const change = unit => form.locator('.seg-cur').first().locator('button').filter({hasText: unit}).click();
  const selector = '#ship-form .collapse:has(.cost-line)';
  const down = await collapseFrames(page, selector, () => change('元'));
  const up = await collapseFrames(page, selector, () => change('円'));
  assert.ok(down[0] > down[1] && down[1] > down[2] && up[0] < up[1] && up[1] < up[2]);
  console.log({down, up});
  await page.emulateMedia({reducedMotion: 'reduce'});
  await change('元');
  assert.equal(await page.locator(selector).evaluate(el => el.offsetHeight), 0);
  await change('円');
  await form.getByText(/先记日元/).waitFor();
  assert.match(await form.locator('.preview').innerText(), /2250 円/);
  await form.locator('#f-ship-packing').fill('100');
  const sent = page.waitForResponse(r => r.url().endsWith('/api/shipments'));
  await form.getByText('创建运输').click();
  const response = await sent;
  assert.equal(response.status(), 200);
  const {id} = await response.json();
  await form.waitFor({state: 'hidden'});
  await page.goto(base + '/#transit');
  const card = page.locator(`.shipment-card[data-id="${id}"]`);
  await card.waitFor();
  assert.equal(await card.getByText('待折算', {exact: true}).count(), 3);
  assert.match(await card.innerText(), /2,?250 円/);
  assert.match(await page.locator('.summary').first().innerText(), /待折算/);
  await card.getByText('编辑', {exact: true}).click();
  assert.equal(await page.locator('#f-edit-cost').inputValue(), '2250');
  assert.equal(await page.locator('#f-edit-duty').inputValue(), '30.01');
  assert.equal(await page.locator('#f-edit-packing').inputValue(), '100');
  assert.ok(await page.locator('#ship-edit-form').evaluate(el => el.scrollWidth <= el.clientWidth));
  await page.getByText(/已记日元/).waitFor();
  console.log('手机未来包裹创建、折算状态与编辑通过');
} finally {
  await browser.close();
}
