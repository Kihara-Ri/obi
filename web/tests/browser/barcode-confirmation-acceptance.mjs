// Hand-confirm a missing NDL barcode, then reuse it from the ledger.
import assert from 'node:assert/strict';
import {chromium} from 'playwright';
import {fastFail, reportFailure} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const browser = await chromium.launch({headless: true});
const context = fastFail(await browser.newContext({viewport: {width: 390, height: 844},
  isMobile: true, hasTouch: true, reducedMotion: 'no-preference'}));
const page = await context.newPage();
const errors = [];
page.on('pageerror', error => errors.push(error.message));
page.on('console', message => { if (message.type() === 'error') errors.push(message.text()); });

const form = page.locator('#record-form');
const openAdd = () => page.getByRole('button', {name: '添加专辑', exact: true}).click();
const enter = async (value) => {
  await form.locator('#record-lookup').click();
  await form.locator('#record-lookup').fill(value);
  await form.locator('.record-barcode-row').getByRole('button', {name: '查询', exact: true}).click();
};

async function verifyHeightTransition(selector, expands, action) {
  const measurement = page.waitForFunction(selector => {
    const panel = document.querySelector(selector);
    const motion = panel?.getAnimations().find(item => item.transitionProperty === 'grid-template-rows' && item.playState === 'running');
    if (!motion) return false;
    const time = motion.currentTime;
    const duration = motion.effect.getTiming().duration;
    motion.pause();
    const heights = [0, duration / 2, duration - .1].map(frame => {
      motion.currentTime = frame;
      return panel.getBoundingClientRect().height;
    });
    motion.currentTime = time;
    motion.play();
    return heights;
  }, selector);
  const [frames] = await Promise.all([measurement, action()]);
  const [start, middle, end] = await frames.jsonValue();
  assert.ok(expands ? start < middle && middle < end : start > middle && middle > end, String([start, middle, end]));
  await page.locator(selector).evaluate(panel => Promise.allSettled(panel.getAnimations().map(item => item.finished)));
}

try {
  await page.route('**/api/covers/fallback', route => route.fulfill({json: {candidate: null}}));
  const state = await (await context.request.get(base + '/api/state')).json();
  const sample = state.records.find(record => record.releaseInfo?.catalogNumber === 'WPCR-0001');
  assert.ok(sample);
  const {barcode, catalogNumber} = sample.releaseInfo;
  await page.goto(base);
  await openAdd();
  await enter(barcode);
  await form.getByText(/^条码查不到，试试唱片编号/).waitFor();
  await enter(catalogNumber);
  const card = form.getByRole('button', {name: new RegExp(catalogNumber)});
  await card.waitFor();
  assert.equal(await card.getAttribute('aria-expanded'), 'true');
  const confirm = form.getByRole('button', {name: `确认条码 ${barcode} 并选用`});
  await confirm.waitFor();
  await verifyHeightTransition('.release-candidates .rcc-collapse', false, () => card.click());
  assert.equal(await card.getAttribute('aria-expanded'), 'false');
  await verifyHeightTransition('.release-candidates .rcc-collapse', true, () => card.click());
  const credits = form.locator('#record-credits');
  assert.equal(await credits.evaluate(el => el.getBoundingClientRect().height), 0);
  await verifyHeightTransition('#record-credits', true, () => confirm.click());
  await verifyHeightTransition('#record-credits', false, () => enter(catalogNumber.replace('-', ' ')));
  await form.getByText('国会图书馆 找到 1 个版本，请选择', {exact: true}).waitFor();
  if (await card.getAttribute('aria-expanded') === 'false') await card.click();
  await verifyHeightTransition('#record-credits', true, () => confirm.click());
  await credits.getByRole('textbox', {name: '艺人', exact: true}).click();
  await credits.getByRole('textbox', {name: '艺人', exact: true}).fill(sample.artist);
  await form.getByText('条码（用户确认）', {exact: true}).waitFor();
  await form.getByRole('radio', {name: '标准塑料盒', exact: true}).click();
  await form.getByRole('button', {name: '无侧标', exact: true}).click();
  // 金额、渠道必填（D-064）：补齐前「还差」列着，补齐后整行收起
  await form.locator('.need-chips').getByRole('button', {name: '买入金额'}).click();
  assert.equal(await page.evaluate(() => document.activeElement?.id), 'f-price');
  await form.locator('#f-price').fill('1000');
  await form.locator('.shop-field').getByRole('button', {name: /示例二手平台$/}).click();
  await form.locator('.need-chips:not(.is-open)').waitFor({state: 'attached'});
  const savedResponse = page.waitForResponse(r => r.url().endsWith('/api/records') && r.request().method() === 'POST');
  await form.getByRole('button', {name: '保存并入库', exact: true}).click();
  const saved = await savedResponse;
  assert.equal(saved.ok(), true, await saved.text());
  await form.waitFor({state: 'detached'});

  await openAdd();
  const lookup = page.waitForResponse(r => r.url().endsWith('/api/catalog/barcode'));
  await enter(barcode);
  const result = await (await lookup).json();
  assert.deepEqual(result.sources, {local: 'found'});
  assert.equal(result.candidates.length, 1);
  assert.equal(result.candidates[0].releaseInfo.barcode, barcode);
  assert.equal(result.candidates[0].releaseInfo.barcodeConfirmedByUser, '1');
  assert.deepEqual(result.candidates[0].releaseInfo.tracklist, ['1-1 Speak to Me']);
  await form.getByText('本地已确认 1 个版本，请选择', {exact: true}).waitFor();
  // 只有一个版本时卡片已经展开。
  await form.getByRole('button', {name: '曲目与版本资料'}).click();
  await form.getByText('Speak to Me', {exact: true}).waitFor();
  assert.deepEqual(errors, []);
  console.log('手机条码确认、保存曲目和再次查询命中本地版本通过');
} catch (error) {
  await reportFailure(browser, process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp', 'barcode-confirmation');
  throw error;
} finally { await browser.close(); }
