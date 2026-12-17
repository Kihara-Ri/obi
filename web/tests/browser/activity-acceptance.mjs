// 手机活动列表与明细的正反向高度和减少动态效果。
import assert from 'node:assert/strict';

export async function checkActivity(page, connection, heightTransition) {
  const activity = connection.locator('.op-log');
  const openActivity = () => activity.locator(':scope > button').click();
  await heightTransition(page, '.mcp-conn .op-log-panel', true, openActivity);
  const entry = activity.locator('.op-log-row').first();
  await entry.waitFor();
  await heightTransition(page, '.mcp-conn .op-detail', true, () => entry.click());
  await heightTransition(page, '.mcp-conn .op-detail', false, () => entry.click());
  await heightTransition(page, '.mcp-conn .op-log-panel', false, openActivity);
  await page.emulateMedia({reducedMotion:'reduce'});
  await openActivity();
  assert.equal(await activity.locator('.op-log-panel').evaluate(el => el.getAnimations().length), 0);
  await openActivity();
  await page.emulateMedia({reducedMotion:'no-preference'});
}

// 原连接只能发起和提交，独立网页登录会话点选审批。
export async function checkApproval(page, base, section, out) {
  const request = page.context().request;
  const name = '活动验收';
  const issued = await request.post(base + '/api/clients/issue', {data:{name, scopes:['listing:read','copy:write']}});
  const {token} = await issued.json();
  assert.ok(token);
  const rpc = async (name, args) => {
    const reply = await request.post(base + '/mcp', {headers:{Authorization:'Bearer ' + token},
      data:{jsonrpc:'2.0',id:1,method:'tools/call',params:{name,arguments:args}}});
    return (await reply.json()).result;
  };
  try {
    const records = (await (await request.get(base + '/api/state')).json()).records;
    const id = records.find(r => ['domestic','overseas'].includes(r.status))?.id;
    assert.ok(id);
    const before = (await rpc('get_listing_package',{id, photos:false})).structuredContent;
    const input = {id, revision:before.revision, title:'验收专辑', body:'验收正文'};
    const action = 'save_listing_copy';
    const {plan} = (await rpc(action,{input})).structuredContent;
    assert.ok(plan);
    assert.equal((await rpc(action,{plan})).isError,true);
    await section.getByRole('button',{name:'全部活动'}).click();
    const log = section.locator('.op-log').first();
    await log.getByRole('button',{name:/待确认/}).first().click();
    await log.getByText(/验收正文/).waitFor();
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    await log.scrollIntoViewIfNeeded();
    await page.screenshot({path:out + '/operation-approval.png'});
    await log.getByRole('button',{name:'允许本次提交'}).click();
    await log.getByText('已允许，等待原连接提交').waitFor();
    const receipt = (await rpc(action,{plan})).structuredContent;
    assert.equal(receipt.verified,true);
    await log.getByRole('button',{name:'刷新'}).click();
    await log.getByRole('button',{name:/已提交/}).first().click();
    await log.getByText(/已回读核验/).first().waitFor();
    await log.getByRole('button',{name:'收起活动'}).click();
  } finally {
    await request.post(base + '/api/clients/revoke',{data:{name}});
  }
}
