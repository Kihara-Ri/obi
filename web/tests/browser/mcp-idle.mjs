// 分组与闲置区：改写 /api/clients 的读取结果造出多次授权，撤销请求在这里拦下，不动真实授权。
import assert from 'node:assert/strict';

export async function checkIdle(page, base, section, heightTransition, out) {
  const real = await (await page.context().request.get(base + '/api/clients')).json();
  const [grant] = real.grants;
  const extra = (id, fields) => ({...grant, id, name: 'ChatGPT', mark: 'GPT', source: 'chatgpt.com', group: 'gpt', ...fields});
  let grants = [...real.grants, extra('g1', {}), extra('g2', {createdAt: grant.createdAt - 9000}),
    extra('i1', {idle: 'superseded', createdAt: grant.createdAt - 90000, lastUsed: null}),
    extra('i2', {idle: 'unused', name: 'Claude', mark: 'CL', group: 'cl', lastUsed: grant.createdAt - 40 * 86400})];
  const sent = [];
  await page.route('**/api/clients', route => route.fulfill({json: {...real, grants}}));
  await page.route('**/api/clients/revoke', route => {
    const {connections} = route.request().postDataJSON();
    sent.push(connections);
    grants = grants.filter(g => !connections.includes('grant:' + g.id));
    return route.fulfill({json: {...real, grants}});
  });
  const refresh = () => page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await refresh();
  await section.getByText('已连接 · 3').waitFor();
  await heightTransition(page, '.mcp-group .collapse', true, () => section.getByRole('button', {name: /ChatGPT.*2 个授权/}).click());
  assert.equal(await section.locator('.mcp-group .mcp-conn-head:visible').count(), 3);
  const member = section.locator('.mcp-group .mcp-conn').first();
  await member.locator('.mcp-conn-head').click();
  await section.getByRole('button', {name: '连接方式'}).scrollIntoViewIfNeeded();
  await page.waitForTimeout(400);
  await page.screenshot({path: out + '/mcp-group.png', fullPage: true});
  await member.locator('.mcp-conn-head').click();
  await heightTransition(page, '.mcp-idle .collapse', true, () => section.getByRole('button', {name: '闲置 · 2'}).click());
  assert.ok(await section.getByText('已有更新的授权 · 未见使用').isVisible());
  assert.ok(await section.getByRole('button', {name: '撤销所选'}).isDisabled());   // 默认不勾选
  await section.getByRole('checkbox', {name: '选择 ChatGPT'}).check();
  await section.getByRole('button', {name: '撤销所选 1 个'}).click();
  await section.getByRole('button', {name: '全选', exact: true}).click();
  await section.getByRole('button', {name: '撤销所选 2 个'}).click();               // 改了选择要重新确认
  assert.deepEqual(sent, []);
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
  await section.locator('.mcp-idle').scrollIntoViewIfNeeded();
  await page.screenshot({path: out + '/mcp-idle.png'});
  await heightTransition(page, '.mcp-idle', false, () => section.getByRole('button', {name: '确认撤销 2 个'}).click());
  assert.deepEqual(sent.map(keys => [...keys].sort()), [['grant:i1', 'grant:i2']]);
  await page.unroute('**/api/clients');
  await page.unroute('**/api/clients/revoke');
  await refresh();
  await section.getByText('已连接 · 1').waitFor();
}
