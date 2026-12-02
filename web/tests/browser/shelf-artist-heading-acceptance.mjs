// 固定样本在窄屏上按艺人分组，长名称可读并且不撑出页面。
import assert from 'node:assert/strict';
import {chromium, devices, webkit} from 'playwright';
import {fastFail, reportFailure, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const output = process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp/obi-listing-browser';
const longNames = [
  'Sample Artist, Another Artist, A Third Artist, A Fourth Artist, And A Fifth Artist',
  'LongUnbrokenArtistName'.repeat(8),
];
const engines = process.env.OBI_LISTING_WEBKIT === '1' ? [chromium, webkit] : [chromium];

for (const engine of engines) {
  const browser = await engine.launch();
  try {
    const page = await fastFail(await browser.newContext({
      ...devices['iPhone 13'], viewport: {width: 390, height: 844}, colorScheme: 'dark',
    })).newPage();
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    page.on('console', message => {if (message.type() === 'error') errors.push(message.text());});
    await page.route('**/api/state', async route => {
      const response = await route.fetch();
      const state = await response.json();
      const copies = state.records.filter(record => record.status === 'domestic');
      assert.ok(copies.length >= longNames.length);
      // 复用固定样本的副本和封面，只在浏览器测试响应里替换两个艺人名。
      for (const [index, name] of longNames.entries()) copies[index].artist = name;
      await route.fulfill({response, json: state});
    });
    await page.goto(base + '/#domestic');
    const sort = page.getByRole('combobox', {name: /^排序方式/u});
    await sort.tap();
    await page.getByRole('option', {name: '按艺人', exact: true}).tap();

    for (const view of ['列表视图', '卡片视图']) {
      await page.getByRole('button', {name: view, exact: true}).tap();
      for (const width of [390, 340, 390]) {
        await page.setViewportSize({width, height: 844});
        await settle(page, ['.shelf-page', '.artist-head']);
        for (const name of longNames) {
          const heading = page.locator('.artist-head .artist-name').filter({hasText: name});
          const result = await heading.evaluate(button => {
            const header = button.closest('.artist-head').getBoundingClientRect();
            const bounds = button.getBoundingClientRect();
            const text = document.createRange();
            text.selectNodeContents(button);
            const lines = [...text.getClientRects()];
            return {
              headerWidth: header.width, buttonWidth: bounds.width,
              buttonHeight: bounds.height, lineHeight: parseFloat(getComputedStyle(button).lineHeight),
              lines: lines.length,
              contained: lines.every(line => line.left >= header.left - 1 && line.right <= header.right + 1),
            };
          });
          assert.ok(result.contained && result.buttonWidth <= result.headerWidth + 1 && result.lines > 1
            && result.buttonHeight <= 2 * result.lineHeight + 1,
            `${view} ${width}px 长艺人名超出标题区域或没有换行 ${JSON.stringify(result)}`);
        }
        assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth),
          `${view} ${width}px 页面出现横向滚动`);
      }
    }
    assert.deepEqual(errors, []);
  } catch (error) {
    await reportFailure(browser, output, `shelf-artist-heading-${engine.name()}`);
    throw error;
  } finally {
    await browser.close();
  }
}
console.log('长艺人名在手机列表和卡片分组中换行，页面无横向滚动');
