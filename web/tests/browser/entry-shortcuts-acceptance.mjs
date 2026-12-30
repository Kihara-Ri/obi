// 从库存、想要和查询实际进入抽屉，验证第一下输入落点和慢请求取消。
import assert from 'node:assert/strict';
import {chromium} from 'playwright';
import {collapseFrames, fastFail, settle} from './acceptance-kit.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const browser = await chromium.launch();
const context = fastFail(await browser.newContext({viewport: {width: 390, height: 844}, isMobile: true, hasTouch: true}));
const page = await context.newPage();
const panel = page.locator('#panel');
const button = name => panel.getByRole('button', {name, exact: true});
const detail = async () => {
  await page.goto(base + '/#domestic');
  await page.reload();
  await page.getByText('In the Court of the Crimson King', {exact: true}).first().tap();
  await settle(page, ['#panel']);
};
async function check(selector, action, reverse) {
  const box = '.collapse:has(> .collapse-inner ' + selector + ')';
  if (reverse) {
    const [a,b,c] = await collapseFrames(page, box, action);
    assert(a < b && b < c);
  } else await action();
  await page.waitForFunction(s => document.querySelector(s) === document.activeElement, selector);
  const field = page.locator(selector);
  assert(await field.evaluate(el => document.activeElement === el), selector);
  await page.keyboard.press('7');
  assert((await field.inputValue()).includes('7'));
  if (reverse) {
    const [a,b,c] = await collapseFrames(page, box, reverse);
    assert(a > b && b > c);
  }
}
try {
  for (const [start, label, selector] of [['记录售出','自定义渠道','#f-channel'],['上架','自定义平台','#f-listing-channel']]) {
    await detail();
    await button(start).tap();
    await settle(page, ['#panel']);
    const toggle = () => button(label).tap();
    await check(selector, toggle, toggle);
  }
  await detail();
  await check('#f-price', () => button('补填买入金额').tap());
  // 「添加专辑」只出现在进行中的委托上：样本里没有，这里自己建一单。
  await page.evaluate(async () => {
    const state = await (await fetch('/api/state', {cache: 'no-store'})).json();
    const response = await fetch('/api/reservations', {method: 'POST', headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({action: 'new_order', expectedRevision: state.settings['reservations-v1']?.revision ?? 0,
        customer: {name: '快捷录入样本'}, order: {}, items: [{title: 'Sample', artist: 'Test'}]})});
    if (!response.ok) throw new Error(await response.text());
  });
  await page.goto(base + '/#reserve');
  await page.reload();
  await page.getByRole('button', {name: /添加/}).first().tap();
  for (const n of [1,2]) await check('#f-reserve-m' + n + '-title', () => panel.locator('.reserve-manual').tap());
  await page.goto(base + '/#lookup');
  await page.reload();
  await page.route('**/api/catalog/barcode', route => route.fulfill({json: {candidates: [
    {id:'discogs:1', title:'Sample', artist:'Test', releaseInfo:{catalogNumber:'ABC-001', discogsReleaseId:'1', format:'CD'}}
  ]}}));
  // 自动找封面会让「换封面」里的按钮一直忙碌，也不该访问外网。
  await page.route('**/api/covers/**', route => route.fulfill({json: {candidate: null, candidates: []}}));
  let finish;
  const pending = new Promise(resolve => { finish = resolve; });
  await page.route('**/api/release-details*', async route => {
    await pending;
    await route.fulfill({json:{releaseInfo:{format:'CD'}}}).catch(() => {});
  });
  await page.getByRole('textbox', {name:'条码、唱片编号或专辑名'}).fill('4901234567894');
  await page.getByRole('button', {name:'查询', exact:true}).tap();
  await page.locator('.rcc-fold').first().tap();
  const add = page.getByRole('button', {name:'以此入库', exact:true});
  await add.tap();
  await page.getByRole('button', {name:'取消读取'}).tap();
  finish();
  await add.waitFor();
  await page.waitForFunction(() => !document.querySelector('.rcc-add').disabled);
  assert.equal(await page.locator('#record-form').count(), 0);
  await add.tap();
  await page.locator('#record-form').waitFor();
  await button('换封面').tap();
  await check('.cover-url input', () => button('从网址').tap());
  console.log('售出、上架、连续手填、待补买入、取消读取与封面网址通过');
} catch (error) {
  console.log((await page.locator('body').innerText()).slice(-320));
  throw error;
} finally { await browser.close(); }
