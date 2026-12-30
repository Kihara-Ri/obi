// One fixed sample through scan, edit, reference-only save, read-back and confirmed replacement.
import assert from 'node:assert/strict';
import {chromium} from 'playwright';
import {collapseFrames, fastFail, reportFailure} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const browser = await chromium.launch({headless: true});
const context = fastFail(await browser.newContext({viewport: {width: 390, height: 844},
  isMobile: true, hasTouch: true, reducedMotion: 'no-preference'}));
const state = async () => (await context.request.get(base + '/api/state')).json();
const [initial, page] = await Promise.all([state(), context.newPage()]);
const copy = initial.records.find(r => r.title === 'Illinois' && r.status === 'domestic');
const codeFor = number => initial.records.find(r => r.releaseInfo?.catalogNumber === number).releaseInfo.barcode;
const codes = {outside: codeFor('EMI-0004'), wrong: codeFor('UICE-0003'), reference: codeFor('WPCR-0001')};
const form = page.locator('#record-form');
const lookupInput = form.locator('#record-lookup');
const lookupButton = form.locator('.record-barcode-row').getByRole('button', {name: '查询', exact: true});
const detail = page.getByRole('dialog', {name: '专辑详情'});
const choose = (text, options) => form.getByRole('button', {name: text, exact: true}).click(options);
const open = async () => {
  await page.goto(base + '/#domestic');
  await page.locator('[data-id="' + copy.id + '"]').getByText('Illinois', {exact: true}).first().click();
};
const edit = () => detail.getByRole('button', {name: '编辑', exact: true}).click();
const lookup = async code => {
  await form.locator('#record-lookup').click();
  await lookupInput.fill(code);
  await lookupButton.click();
};
const save = async () => {
  const [response] = await Promise.all([
    page.waitForResponse(r => r.url().endsWith('/api/records/metadata') && r.request().method() === 'POST'),
    choose('保存修改'),
  ]);
  assert.equal(response.status(), 200, await response.text());
  await detail.waitFor();
  return (await state()).records.find(r => r.id === copy.id);
};

try {
  await context.addInitScript(({outside, wrong, reference}) => {
    navigator.mediaDevices.getUserMedia = async () => {
      const image = document.createElement('canvas');
      image.width = 1000; image.height = 1000;
      const ctx = image.getContext('2d');
      let frame = 0;
      const paint = () => {ctx.fillStyle = frame++ % 2 ? 'black' : 'white'; ctx.fillRect(0, 0, 1000, 1000);};
      paint();
      const stream = image.captureStream(24);
      const timer = setInterval(() => stream.active ? paint() : clearInterval(timer), 40);
      return stream;
    };
    navigator.mediaDevices.enumerateDevices = async () => [];
    window.BarcodeDetector = class {
      async detect(surface) {
        if (!(surface instanceof HTMLVideoElement)) {
          if (!window.holdPhotoRead) return [];
          return new Promise(resolve => {window.finishPhotoRead = () => resolve([{rawValue: wrong}]);});
        }
        if (window.pauseScanHits) return [];
        return [[outside, 0, 5], [wrong, 450, 430], [reference, 450, 465]].map(([rawValue, x, y]) =>
          ({rawValue, boundingBox: {x, y, width: 55, height: 12}}));
      }
    };
  }, codes);
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  page.on('console', msg => { if (msg.type() === 'error' && !msg.location().url.endsWith('/api/catalog/barcode/verify')) errors.push(msg.text()); });
  await page.route('**/api/covers/fallback', route => route.fulfill({json: {candidate: null}}));
  await page.route('**/api/catalog/front-cover?**', route => route.fulfill({json: {cover: ''}}));
  await open();
  await edit();
  const tray = page.getByRole('group', {name: '选择条码'});
  const searches = [];
  page.on('request', r => { if (r.url().endsWith('/api/catalog/barcode')) searches.push(r.postDataJSON().barcode); });
  const [a, b, c] = await collapseFrames(page, '.scan-choice-panel', () => choose('扫描条码'));
  assert.ok(a < b && b < c);
  assert.equal(await tray.getByRole('button', {name: codes.outside, exact: true}).count(), 0);
  assert.deepEqual(searches, []);
  await page.evaluate(() => {window.pauseScanHits = true;});
  const close = await collapseFrames(page, '.scan-choice-panel', () => tray.getByRole('button', {name: '重扫'}).click());
  assert.ok(close[0] > close[1] && close[1] > close[2]);
  await page.evaluate(() => {window.pauseScanHits = false;});
  await tray.getByRole('button', {name: codes.reference, exact: true}).click();
  await form.getByText(/没连上/).waitFor();
  assert.deepEqual(searches, [codes.reference]);

  let started, failOld;
  const oldRequest = new Promise(resolve => {started = resolve;});
  await page.route('**/api/catalog/barcode/verify', async route => {
    if (route.request().postDataJSON().barcode !== codes.wrong) return route.fallback();
    await new Promise(resolve => {failOld = resolve; started();});
    await route.fulfill({status: 400, json: {error: '旧条码模拟失败'}}).catch(() => {});
  });
  await form.locator('#record-lookup').click();
  await lookupInput.fill(codes.wrong);
  await oldRequest;
  await lookupInput.fill(codes.reference);
  failOld();
  await lookupButton.click();
  await form.locator('.release-candidates').getByRole('button', {name: /Illinois/}).first().waitFor();
  await choose('使用作品资料');
  await form.locator('#record-medium').getByRole('button', {name: 'CD', exact: true}).click();
  await form.getByText(/作品已找到 · 实体版本待核对/).waitFor();
  assert.ok(!searches.includes(codes.wrong));

  // 数字参考按「待核对」手动录入：地区在「这一张」里选，只有具体地区（D-064 去掉了「地区待核对」）
  // 版本卡的「更正资料」只属于已绑定版本：手动录入（待核对）时没有这个按钮，更正内容收在关着的 Collapse 里（inert）
  assert.equal(await form.getByRole('button', {name: /更正资料/}).count(), 0);
  assert.ok(await form.locator('#record-fix').evaluate(el => el.hasAttribute('inert')));
  const needs = form.locator('.need-chips');
  await needs.getByRole('button', {name: '地区', exact: true}).waitFor();
  const picker = form.locator('#record-region');
  const region = picker.getByRole('combobox', {name: /^地区/});
  const options = picker.getByRole('listbox', {name: '地区', exact: true});
  assert.equal(await region.evaluate(el => el.tagName), 'BUTTON');
  assert.equal(await picker.locator('input, [contenteditable=true]').count(), 0);
  await region.tap();
  await options.waitFor();
  assert.equal(await options.getByRole('option', {name: /（JA）$/}).count(), 0);
  assert.equal(await options.getByRole('option', {name: '地区待核对', exact: true}).count(), 0);
  await options.getByRole('option', {name: '日本（JP）', exact: true}).tap();
  await options.waitFor({state: 'hidden'});
  assert.match(await region.innerText(), /日本（JP）/);
  await needs.getByRole('button', {name: '地区', exact: true}).waitFor({state: 'detached'});
  await form.locator('#record-obi').getByText('日本发行必选', {exact: true}).waitFor();
  await choose('无侧标');
  const digital = await save();
  assert.equal(digital.releaseInfo.itunesId, '1458696389');
  assert.equal(digital.releaseInfo.country, '');
  assert.equal(digital.releaseInfo.countryOverride, 'JP');
  assert.equal(digital.releaseInfo.releaseDate, '');
  assert.equal(digital.releaseInfo.discCount, '');
  assert.equal(digital.price, copy.price);
  assert.equal(digital.photoCount, copy.photoCount);

  await open();
  await detail.getByRole('button', {name: /发行资料/}).click();
  await page.getByText('数字参考', {exact: true}).waitFor();
  await page.getByText('地区（手动补录）', {exact: true}).waitFor();
  await page.getByText('日本（JP）', {exact: true}).waitFor();
  await page.getByText('数字参考曲目', {exact: false}).first().waitFor();
  await page.getByRole('button', {name: '返回专辑详情', exact: true}).click();
  await edit();
  await lookup(codes.outside);
  await form.locator('.release-candidates').getByRole('button', {name: /EMI-0004/}).first().waitFor();
  await choose('选用此版本');
  await form.getByText('已确认 ·', {exact: false}).first().waitFor();
  const physical = await save();
  assert.equal(physical.releaseInfo.discogsReleaseId, '7714607');
  assert.equal(physical.releaseInfo.barcode, codes.outside);
  assert.equal(physical.releaseInfo.country, 'US');
  assert.equal(physical.releaseInfo.countryOverride, 'JP');
  await detail.getByRole('button', {name: /发行资料/}).click();
  await page.getByText('资料库地区', {exact: true}).waitFor();
  await page.getByText('美国（US）', {exact: true}).waitFor();
  await page.getByRole('button', {name: '返回专辑详情', exact: true}).click();
  await edit();
  await form.getByRole('button', {name: /更正资料/}).click();
  const fix = form.locator('.rmf-region');
  const fixRegion = fix.getByRole('combobox', {name: /^发行地区/});
  const fixOptions = fix.getByRole('listbox', {name: '发行地区', exact: true});
  assert.match(await fixRegion.innerText(), /日本（JP）/);
  await fixRegion.press('ArrowDown');
  await fixOptions.waitFor();
  assert.equal(await fixOptions.getByRole('option', {name: '地区待核对', exact: true}).count(), 0);
  await fixRegion.press('Home');
  await fixRegion.press('Enter');
  await fixOptions.waitFor({state: 'hidden'});
  assert.match(await fixRegion.innerText(), /沿用原地区/);
  // 沿用资料库的美国：侧标提示换成外版口径，已选的「无侧标」保留
  await form.locator('#record-obi').getByText(/其他地区如有侧标/).waitFor();
  const restored = await save();
  assert.equal(restored.releaseInfo.countryOverride, '');
  await detail.getByText('美国', {exact: true}).waitFor();

  await page.goto(base + '/#domestic');
  await page.getByRole('button', {name: '添加专辑', exact: true}).click();
  const sampleCover = initial.records.find(r => r.cover?.startsWith('/api/cover/')).cover;
  const cover = await context.request.get(base + sampleCover);
  assert.ok(cover.ok());
  await page.evaluate(() => {window.holdPhotoRead = true;});
  await form.locator('input[type=file][multiple]').setInputFiles({name: 'sample-cover.png', mimeType: cover.headers()['content-type'], buffer: await cover.body()});
  await page.waitForFunction(() => typeof window.finishPhotoRead === 'function');
  await lookup(codes.reference);
  await form.getByText(/仅找到 1 条数字参考/).waitFor();
  const photoOpen = await collapseFrames(page, '#record-photo-code', () => page.evaluate(() => window.finishPhotoRead()));
  assert.ok(photoOpen[0] < photoOpen[1] && photoOpen[1] < photoOpen[2]);
  await form.getByRole('button', {name: '使用照片条码', exact: true}).waitFor();
  assert.equal(await form.locator('#record-lookup').inputValue(), codes.reference);
  const photoClose = await collapseFrames(page, '#record-photo-code', () => choose('使用照片条码'));
  assert.ok(photoClose[0] > photoClose[1] && photoClose[1] > photoClose[2]);
  // 照片条码查了：样本里没有这一码 → 输入框换成唱片编号，条码记着（D-064）
  await form.getByText(/^条码查不到，试试唱片编号/).waitFor();
  assert.equal(await form.locator('#record-lookup').inputValue(), '');
  assert.match(await form.locator('#record-lookup').getAttribute('placeholder'), /唱片编号/);
  assert.deepEqual(errors, []);
  console.log('手机验收通过，含选码动画、丢弃过期请求、数字参考保存及地区更正的正反过渡');
} catch (error) {
  await reportFailure(browser, process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp', 'release-identification');
  throw error;
} finally {
  await browser.close();
}
