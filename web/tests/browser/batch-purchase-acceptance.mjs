// Real phone viewport; choose two physical copies through the existing release lookup and save one order.
import assert from 'node:assert/strict';
import {chromium} from 'playwright';
import {fastFail, reportFailure} from './acceptance-kit.mjs';
const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const browser = await chromium.launch({headless:true});
const context = fastFail(await browser.newContext({viewport:{width:390,height:844},isMobile:true,hasTouch:true,reducedMotion:'no-preference'}));
const page = await context.newPage();
const errors=[];page.on('pageerror',e=>errors.push(e.message));
try {
  await page.route('**/api/covers/fallback', route=>route.fulfill({json:{candidate:null}}));
  const before=await (await context.request.get(base+'/api/state')).json();
  const sample=before.records.find(r=>r.releaseInfo?.catalogNumber==='WPCR-0001');
  assert.ok(sample);
  const {barcode,catalogNumber}=sample.releaseInfo;
  await page.goto(base);
  await page.getByRole('button',{name:'批量采购',exact:true}).click();
  await page.locator('.shop-field').getByRole('button',{name:/示例二手平台$/}).click();
  await page.locator('#batch-coupon').fill('201');
  await page.locator('#batch-postage').fill('101');
  await page.locator('#batch-fees').fill('0.03');
  await page.locator('#batch-order').fill('DEMO-BATCH-TEST');
  for (const price of ['1000','2000']) {
    await page.getByRole('button',{name:'＋ 添加一张专辑',exact:true}).click();
    const form=page.locator('#record-form');
    const enter=async value=>{await form.locator('#record-lookup').fill(value);await form.locator('.record-barcode-row').getByRole('button',{name:'查询',exact:true}).click();};
    await enter(barcode);
    await form.getByText(/^条码查不到，试试唱片编号/).waitFor();
    await enter(catalogNumber);
    const card=form.getByRole('button',{name:new RegExp(catalogNumber)});
    await card.waitFor(); // 只有一个版本时卡片已经展开
    await form.getByRole('button',{name:`确认条码 ${barcode} 并选用`}).click();
    const artist=form.locator('#record-credits').getByRole('textbox',{name:'艺人',exact:true});
    await form.getByText('条码（用户确认）',{exact:true}).waitFor();
    await artist.click();
    await artist.fill(sample.artist);
    await artist.blur();
    await form.getByRole('radio',{name:'标准塑料盒',exact:true}).click();
    await form.getByRole('button',{name:'无侧标',exact:true}).click();
    await form.locator('#f-price').fill(price);
    await form.locator('.need-chips:not(.is-open)').waitFor({state:'attached'});
    await form.getByRole('button',{name:'加入本批',exact:true}).click();
    await page.getByRole('button',{name:'＋ 添加一张专辑',exact:true}).waitFor();
  }
  await page.getByText('实付合计 2900 JPY').waitFor();
  if (process.env.OBI_PREVIEW_SCREENSHOTS) await page.screenshot({path:process.env.OBI_PREVIEW_SCREENSHOTS+'/batch-review.png'});
  const saved=page.waitForResponse(r=>r.url().endsWith('/api/records')&&r.request().method()==='POST');
  await page.getByRole('button',{name:'批量入库 2 张',exact:true}).click();
  const resp=await saved;
  assert.equal(resp.status(),200,await resp.text());
  const body=resp.request().postDataJSON(), receipt=await resp.json();
  assert.equal(receipt.ids.length,2);
  assert.deepEqual(body.items.map(r=>r.coupon),['101','100']);
  assert.deepEqual(body.items.map(r=>r.buyPostage),['51','50']);
  assert.deepEqual(body.items.map(r=>r.fees),['0.02','0.01']);
  assert.ok(body.items.every(r=>r.note.includes('DEMO-BATCH-TEST')));
  const after=await (await context.request.get(base+'/api/state')).json();
  assert.equal(after.records.length,before.records.length+2);
  assert.deepEqual(errors,[]);
  console.log('batch purchase mobile: 2 copies, 201 yen coupon, 101 yen postage, 3 cents fees, one atomic receipt');
} catch(error) {await reportFailure(browser,process.env.OBI_PREVIEW_SCREENSHOTS || '/tmp','batch-purchase');throw error;} finally {await browser.close();}
