// 从库存详情进入上架文案，验证分行、复制、返回及窄屏布局。
import assert from 'node:assert/strict';
import {chromium} from 'playwright';
import {fastFail, reportFailure, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const output = process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp';
const browser = await chromium.launch();
try {
  for (const width of [390, 320]) {
    const context = fastFail(await browser.newContext({viewport: {width, height: 760}, colorScheme: 'dark',
      reducedMotion: width === 320 ? 'reduce' : 'no-preference'}));
    await context.grantPermissions(['clipboard-read', 'clipboard-write'], {origin: base});
    const page = await context.newPage();
    const title = '青空乐团 春日 单曲 CD 日版 SAMPLE-001';
    const body = '《晴天，收录。》主题曲，旋律轻快。\r\n日版，编号 A-1，日本制造，1CD，收录两曲。透明盒，附图册、海报。这份无侧标。';
    const rows = ['《晴天，收录。》主题曲，旋律轻快。', '日版', '编号 A-1', '日本制造', '1CD', '收录两曲。', '透明盒', '附图册、海报。', '这份无侧标。'];
    const repeat = width === 320 ? 4 : 1;
    await page.route(/\/api\/state(\?|$)/u, async route => {
      const response = await route.fetch(), state = await response.json();
      for (const r of state.records || []) r.salesCopy = {title, body: body.repeat(repeat), needsReview: width === 390};
      await route.fulfill({response, json: state});
    });
    await page.goto(base + '/#overseas');
    const button = name => page.getByRole('button', {name, exact: true});
    await button('Lift Your Skinny Fists Like Antennas to Heaven').click();
    const entry = page.getByRole('button', {name: /上架文案/});
    async function frames(selector, action, increasing) {
      if (width === 320) return action();
      const pending = page.waitForFunction(selector => {
        const el = document.querySelector(selector);
        const animation = el?.getAnimations().find(a => a.playState === 'running');
        if (!animation) return false;
        const before = animation.currentTime;
        animation.pause();
        const values = [0, .5, .999].map(t => {
          animation.currentTime = t * animation.effect.getTiming().duration;
          return el.tagName === 'svg' ? Number(getComputedStyle(el).opacity) : el.getBoundingClientRect().x;
        });
        animation.currentTime = before;
        animation.play();
        return values;
      }, selector);
      const [result] = await Promise.all([pending, action()]);
      const values = await result.jsonValue();
      console.log(selector, values);
      const [a,b,c] = increasing ? values : values.reverse();
      assert.ok(a < b && b < c);
    }
    const panel = '.drawer-page:has(.listing-copy)';
    await frames(panel, () => entry.click(), false);
    await settle(page, ['.listing-copy']);
    const lines = Array(repeat).fill(rows).flat();
    assert.deepEqual(await page.locator('.listing-copy-line').allTextContents(), lines);
    assert.ok(await page.locator('.listing-copy').evaluate(el => el.scrollWidth <= el.clientWidth));
    await page.screenshot({path: output + '/listing-copy-' + width + '.png'});
    for (const [name, value] of [['复制标题', title], ['复制正文', lines.join('\n')], ['复制文案', title + '\n\n' + lines.join('\n')]]) {
      const target = button(name);
      const rect = await target.boundingBox();
      assert.ok(rect.y >= 0 && rect.y + rect.height <= 760);
      if (name === '复制文案') {
        const check = '.copy-action.primary svg:last-child';
        await frames(check, () => target.click(), true);
      } else await target.click();
      await target.locator('.is-done').waitFor();
      assert.equal(await page.evaluate(() => navigator.clipboard.readText()), value);
    }
    if (width === 390) await page.waitForFunction(() => getComputedStyle(document.querySelector('.copy-action.primary svg:last-child')).opacity === '1');
    await frames('.copy-action.primary svg:last-child', async () => {}, false);
    await frames(panel, () => button('返回专辑详情').click(), true);
    await entry.waitFor();
    await context.close();
  }
} catch (error) {
  await reportFailure(browser, output, 'listing-copy');
  throw error;
} finally { await browser.close(); }
