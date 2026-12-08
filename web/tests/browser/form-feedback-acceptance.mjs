// 使用隔离固定样本，验证手机 / 桌面抽屉里的字段定位和保存失败反馈。
import assert from 'node:assert/strict';
import {chromium} from 'playwright';

const base = process.env.OBI_FORM_URL;
assert.match(base || '', /^http:\/\/127\.0\.0\.1:\d+$/u);
const browser = await chromium.launch({headless: true});
const failures = [];

async function visibleInBody(page, selector) {
  const positions = await page.locator(selector).evaluate(el => {
    const body = el.closest('.drawer-body').getBoundingClientRect(), box = el.getBoundingClientRect();
    return {top: box.top - body.top, bottom: body.bottom - box.bottom};
  });
  assert.ok(positions.top >= -1 && positions.bottom >= -1, JSON.stringify(positions));
}

async function setField(page, selector, value) {
  // 手机抽屉里也是就地输入（2026-12-07 取消聚焦输入层）：点按后直接在原框里填
  const field = page.locator(selector);
  await field.click();
  await field.fill(value);
}

async function openRecord(page) {
  await page.getByRole('button', {name: 'In the Court of the Crimson King', exact: true}).click();
  await page.locator('#panel').getByRole('button', {name: '编辑', exact: true}).click();
  await page.locator('#record-form').waitFor();
  await page.waitForTimeout(550);
}

try {
  for (const mobile of [true, false]) {
    const context = await browser.newContext({viewport: mobile ? {width: 390, height: 844} : {width: 1280, height: 900},
      isMobile: mobile, hasTouch: mobile});
    const page = await context.newPage();
    page.on('pageerror', error => failures.push(error.message));
    page.on('console', message => {if (message.type() === 'error' && !message.text().includes('400 (Bad Request)')) failures.push(message.text());});
    await page.goto(base + '/');
    await page.getByRole('button', {name: '添加专辑', exact: true}).click();
    await page.waitForTimeout(300);
    // 专辑表单不再弹字段错误：底栏「还差 N 项」列出缺项，保存按钮灰着，点保存 / 点胶囊都跳到对应字段（D-064）
    const needs = page.locator('#record-form .need-chips');
    const save = page.getByRole('button', {name: '保存并入库', exact: true});
    await needs.getByRole('button', {name: '发行版', exact: true}).waitFor();
    assert.match(await needs.innerText(), /还差 \d+ 项/);
    assert.match(await save.getAttribute('class'), /is-waiting/);
    await page.getByRole('button', {name: '国内库存', exact: true}).click();
    await page.locator('#record-form .drawer-body').hover();
    await page.mouse.wheel(0, 2000);
    await save.click();
    assert.equal(await page.evaluate(() => document.activeElement?.id), 'record-lookup');
    // 平滑滚动结束后输入框在抽屉可视区内
    await page.waitForFunction(() => {
      const el = document.getElementById('record-lookup'), body = el.closest('.drawer-body').getBoundingClientRect(), box = el.getBoundingClientRect();
      return box.top >= body.top - 1 && box.bottom <= body.bottom + 1;
    });
    assert.equal(await page.locator('.form-field-error').count(), 0);
    await page.mouse.wheel(0, 2000);
    await needs.getByRole('button', {name: '买入金额', exact: true}).click();
    assert.equal(await page.evaluate(() => document.activeElement?.id), 'f-price');
    await page.locator('#f-price').fill('1200');
    await needs.getByRole('button', {name: '买入金额', exact: true}).waitFor({state: 'detached'});
    await context.close();

    const next = await browser.newContext({viewport: mobile ? {width: 390, height: 844} : {width: 1280, height: 900},
      isMobile: mobile, hasTouch: mobile});
    const tab = await next.newPage();
    tab.on('pageerror', error => failures.push(error.message));
    tab.on('console', message => {if (message.type() === 'error' && !message.text().includes('400 (Bad Request)')) failures.push(message.text());});
    await tab.goto(base + '/');
    await openRecord(tab);
    await setField(tab, '#f-note', '示例：验收字段提示');
    const chips = tab.locator('#record-form .need-chips');
    // 旧记录缺的资料项也要补齐（服务端同口径拒收）：每次点第一枚胶囊补上，直到整行收起
    const seen = [];
    for (let label; (label = await chips.locator('li:not(.is-leaving) .need-chip').first().innerText({timeout: 1500}).catch(() => '')); ) {
      assert.ok(!seen.includes(label), '同一项补了还在：' + label);
      seen.push(label);
      await chips.getByRole('button', {name: label, exact: true}).click();
      if (label === '发行版') {
        // 没绑定过版本的旧记录：查两次都没有，才出现「手动录入」（样本服务不连外网）
        for (let i = 0; i < 2; i++) {
          await tab.locator('#record-lookup').fill('ZZ-000' + i);
          await tab.locator('.record-barcode-row').getByRole('button', {name: '查询', exact: true}).click();
          await tab.locator('.lookup-status-text').filter({hasText: /查不到|暂时不可用|没有/}).waitFor({timeout: 15000});
        }
        await tab.getByRole('button', {name: /^手动录入/}).click();
      } else if (label === '侧标') await tab.locator('#record-obi').getByRole('button', {name: '无侧标'}).click();
      else if (label === '包装') await tab.locator('#record-packaging').getByRole('radio', {name: '标准塑料盒', exact: true}).click();
      else if (label === '介质') await tab.locator('#record-medium').getByRole('button', {name: 'CD', exact: true}).click();
      else if (label === '地区') { await tab.locator('#record-region [role=combobox]').click(); await tab.getByRole('option', {name: '日本（JP）', exact: true}).click(); }
      else throw new Error('样本缺了意料外的项：' + label);
      await chips.getByRole('button', {name: label, exact: true}).waitFor({state: 'detached'});
    }
    await tab.locator('#record-form .need-chips:not(.is-open)').waitFor({state: 'attached'});
    await tab.route('**/api/records/metadata', route => route.fulfill({status: 400, contentType: 'application/json', body: '{"error":"验收保存失败"}'}));
    await tab.getByRole('button', {name: '保存修改', exact: true}).click();
    await tab.locator('.form-footer-error').getByText('验收保存失败').waitFor();
    assert.equal(await tab.locator('#record-form').count(), 1);
    await next.close();

    const saleContext = await browser.newContext({viewport: mobile ? {width: 390, height: 844} : {width: 1280, height: 900},
      isMobile: mobile, hasTouch: mobile});
    const sale = await saleContext.newPage();
    sale.on('pageerror', error => failures.push(error.message));
    sale.on('console', message => {if (message.type() === 'error') failures.push(message.text());});
    await sale.goto(base + '/');
    await sale.getByRole('button', {name: 'In the Court of the Crimson King', exact: true}).click();
    await sale.locator('#panel').getByRole('button', {name: '记录售出', exact: true}).click();
    await sale.waitForTimeout(300);
    await sale.locator('#sale-form button[type=submit]').click();
    await sale.getByText('请填写此项', {exact: true}).waitFor();
    assert.equal(await sale.locator('#f-gross').getAttribute('aria-invalid'), 'true');
    await visibleInBody(sale, '.form-field-error');
    await setField(sale, '#f-gross', '120');
    await sale.locator('.form-field-error').waitFor({state: 'detached'});
    await saleContext.close();
  }
  assert.deepEqual(failures, []);
  console.log('手机与桌面：还差 N 项跳转与补齐、旧记录补资料、保存失败提示、售出必填提示通过');
} finally {await browser.close();}
