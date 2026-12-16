// 固定样本的真实「售出中 → 修改费用」入口。只替换报价，请求经服务端保存并回读。
import assert from 'node:assert/strict';
import {chromium, devices} from 'playwright';
import {collapseFrames, fastFail, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const browser = await chromium.launch();
try {
  const page = await fastFail(await browser.newContext({...devices['iPhone 13'], colorScheme: 'dark'})).newPage();
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  let available = false;
  await page.route('**/api/rate?*', route => {
    const date = new URL(route.request().url()).searchParams.get('date');
    return route.fulfill({json: {requestedDate: date, quoteDate: date,
      rate: available ? '4.14' : null, status: available ? 'exact' : 'unavailable'}});
  });
  await page.goto(base + '/#shipping');
  const edit = () => page.getByText('修改费用', {exact: true}).first().tap();
  await edit();
  const postage = page.locator('#f-sale-postage');
  const packing = page.locator('#f-sale-packing');
  const selector = '.money-control:has(#f-sale-postage) .collapse';
  const select = unit => page.getByRole('group', {name: '寄出运费币种'}).getByRole('button', {name: unit}).tap();
  await settle(page, ['#f-sale-postage']);
  await select('円');
  const up = await collapseFrames(page, selector, () => postage.fill('1000'));
  await page.locator(selector).getByText('暂无可靠汇率').waitFor();
  for (const amount of ['1', '1000']) {
    const movement = page.waitForFunction(selector => {
      const hint = document.querySelector(selector + ' .money-hint');
      const motion = hint.getAnimations().find(a => a.transitionProperty === 'margin-left');
      if (!motion) return false;
      motion.pause();
      const frames = [0, .5, 1].map(fraction => {
        motion.currentTime = fraction * motion.effect.getTiming().duration;
        return hint.getBoundingClientRect().left;
      });
      motion.finish();
      return frames;
    }, selector);
    await postage.fill(amount);
    const [start, mid, end] = await (await movement).jsonValue();
    console.log({amount, start, mid, end});
    assert.ok(amount === '1' ? start < mid && mid < end : start > mid && mid > end);
  }
  await page.getByText('保存费用', {exact: true}).tap();
  await page.locator('#f-sale-postage[aria-invalid=true]').waitFor();
  const down = await collapseFrames(page, selector, () => select('元'));
  assert.ok(up[0] < up[1] && up[1] < up[2] && down[0] > down[1] && down[1] > down[2]);
  console.log({up, down});
  available = true;
  await page.emulateMedia({reducedMotion: 'reduce'});
  await select('円');
  await page.locator(selector).getByText('≈ 41.40 元').waitFor();
  assert.equal(await page.locator(selector).evaluate(el => el.getAnimations().length), 0);
  await packing.fill('3.50');
  await packing.blur();
  assert.equal(await postage.inputValue(), '1000');
  assert.equal(await page.locator('dialog[open]').count(), 0);
  assert.equal(await page.getByRole('group',{name:'打包费币种'}).getByRole('button',{name:'元'}).getAttribute('aria-pressed'), 'true');
  for (const width of [320, 375, 390]) {
    await page.setViewportSize({width, height: 844});
    for (const amount of ['1', '100', '10000', '1000']) {
      await postage.fill(amount);
      await checkAlignment(width);
    }
    assert.ok(await postage.evaluate(el => el.clientWidth > 45 && el.form.scrollWidth <= el.form.clientWidth));
  }
  async function checkAlignment(width) {
    const alignment = await postage.evaluate(el => {
      const control = el.closest('.money-control');
      const range = document.createRange();
      range.selectNodeContents(control.querySelector('.money-hint'));
      const hint = range.getBoundingClientRect();
      const input = el.getBoundingClientRect();
      const font = getComputedStyle(el);
      // 输入框用等宽数字。独立测量实际字形，Canvas 默认使用比例数字。
      const probe = document.createElement('span');
      Object.assign(probe.style, {position: 'absolute', visibility: 'hidden', whiteSpace: 'pre',
        fontFamily: font.fontFamily, fontWeight: font.fontWeight, fontSize: font.fontSize,
        fontVariantNumeric: font.fontVariantNumeric});
      probe.textContent = el.value;
      document.body.append(probe);
      const first = input.right - parseFloat(font.paddingRight) - probe.getBoundingClientRect().width;
      probe.remove();
      return {
        value: el.value, offset: hint.left - first,
        gap: hint.top - input.bottom,
        clearance: control.getBoundingClientRect().right - hint.right,
      };
    });
    console.log({width, ...alignment});
    assert.ok(Math.abs(alignment.offset) <= 1 && alignment.gap >= 0 && alignment.clearance >= 0);
  }
  if (process.env.OBI_PREVIEW_SCREENSHOTS) await page.screenshot({path:process.env.OBI_PREVIEW_SCREENSHOTS+'/inline-currency.png'});
  const saved = page.waitForResponse(r => r.url().endsWith('/api/sale-update'));
  await page.getByText('保存费用', {exact: true}).tap();
  const response = await saved;
  assert.equal(response.status(), 200);
  assert.equal(response.request().postDataJSON().postage, '41.40');
  await postage.waitFor({state:'hidden'});
  await page.reload();
  await edit();
  assert.equal(await postage.inputValue(), '41.40');
  assert.equal(await packing.inputValue(), '3.50');
  assert.deepEqual(errors, []);
} finally {
  await browser.close();
}
