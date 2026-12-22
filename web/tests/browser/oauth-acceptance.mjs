// Drive the real login and consent pages from an isolated client origin.
import {checkIdle} from './mcp-idle.mjs';
import {checkActivity, checkApproval} from './activity-acceptance.mjs';
import assert from 'node:assert/strict';
import {createHash, createHmac, randomBytes} from 'node:crypto';
import {mkdir, mkdtemp} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {chromium} from 'playwright';
import {fastFail, reportFailure, settle} from './acceptance-kit.mjs';
import {verifyDeviceApproval, verifyWantedEdit} from './device-approval.mjs';
import {verifyRecordCorrection} from './record-correction-acceptance.mjs';

const base = process.env.LISTING_ACCEPTANCE_URL;
assert.match(base, /^http:\/\/127\.0\.0\.1:\d+$/);
const callback = base.replace('127.0.0.1', 'localhost') + '/oauth-fixture/callback';
const clientPage = callback.replace('/callback', '/connect');
const verifier = randomBytes(32).toString('base64url');
const challenge = createHash('sha256').update(verifier).digest('base64url');
const out = process.env.OBI_PREVIEW_SCREENSHOTS || await mkdtemp(join(tmpdir(), 'obi-oauth-shots.'));
await mkdir(out, {recursive: true});
function fixtureCode() {
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(Math.floor(Date.now() / 30000)));
  const digest = createHmac('sha1', '12345678901234567890').update(counter).digest();
  return String((digest.readUInt32BE(digest.at(-1) & 15) & 0x7fffffff) % 1_000_000).padStart(6, '0');
}

async function heightTransition(page, selector, expands, action) {
  const sample = page.waitForFunction(selector => {
    const panel = document.querySelector(selector);
    const motion = panel?.getAnimations().find(a => a.playState === 'running'
      && (a.effect.getKeyframes()[0].height || a.transitionProperty === 'grid-template-rows'));
    if (!motion) return false;
    const at = motion.currentTime;
    const {duration} = motion.effect.getTiming();
    motion.pause();
    const heights = [0, duration / 2, duration - .1].map(time => {
      motion.currentTime = time;
      return panel.getBoundingClientRect().height;
    });
    motion.currentTime = at;
    motion.play();
    return heights;
  }, selector);
  const [frames] = await Promise.all([sample, action()]);
  const [start, middle, end] = await frames.jsonValue();
  assert.ok(expands ? start < middle && middle < end : start > middle && middle > end, String([start, middle, end]));
  await settle(page, [selector]);
}

const browser = await chromium.launch();
try {
  const context = fastFail(await browser.newContext({viewport: {width: 390, height: 844}}));
  const page = await context.newPage();
  const exceptions = [];
  page.on('pageerror', error => exceptions.push(error.message));
  await page.route(callback + '?**', route => route.fulfill({body: 'Isolated callback'}));
  const registered = await context.request.post(base + '/oauth/register', {data: {
    redirect_uris: [callback], token_endpoint_auth_method: 'none', client_name: '库存核对客户端',
    client_purpose: '固定样本测试', grant_types: ['authorization_code', 'refresh_token'],
  }});
  assert.equal(registered.status(), 201);
  const client = await registered.json();
  const start = async scope => {
    const state = randomBytes(18).toString('base64url');
    const query = new URLSearchParams({client_id: client.client_id, response_type: 'code', redirect_uri: callback,
      resource: base + '/mcp', scope, code_challenge: challenge, code_challenge_method: 'S256', state});
    await page.route(clientPage, route => route.fulfill({contentType: 'text/html; charset=utf-8',
      body: `<a href="${base}/oauth/authorize?${query.toString().replaceAll('&', '&amp;')}">连接 Obi</a>`}), {times: 1});
    await page.goto(clientPage);
    await page.getByRole('link', {name: '连接 Obi'}).click();
    return state;
  };
  const state = await start('inventory:read record:correct');
  const login = page.getByRole('textbox', {name: /6 位动态码/});
  await login.waitFor();
  await heightTransition(page, '.consent-card', true, () => login.fill(fixtureCode()));
  await page.getByRole('heading', {name: '申请的权限'}).waitFor();
  assert.ok(await page.getByText('国内实物库存', {exact: true}).isVisible());
  assert.ok(await page.getByText('更正副本标题和版号', {exact: true}).isVisible());
  assert.ok(await page.getByText('用途（自报）').isVisible());
  assert.ok(await page.getByText(client.client_id, {exact: true}).isVisible());
  assert.ok(await page.getByRole('radio', {name: /仅本次/}).isChecked());
  await page.getByRole('radio', {name: /允许至撤销/}).check();
  await page.getByRole('button', {name: '允许', exact: true}).click();
  await page.waitForURL(callback + '?**');
  const params = new URL(page.url()).searchParams;
  assert.equal(params.get('state'), state);
  assert.equal(params.get('iss'), base);
  const exchanged = await context.request.post(base + '/oauth/token', {form: {
    grant_type: 'authorization_code', client_id: client.client_id, redirect_uri: callback,
    resource: base + '/mcp', code: params.get('code'), code_verifier: verifier,
  }});
  assert.equal(exchanged.status(), 200);
  const tokens = await exchanged.json();
  const list = () => context.request.post(base + '/mcp', {
    headers: {Authorization: `Bearer ${tokens.access_token}`}, data: {jsonrpc: '2.0', id: 1, method: 'tools/list'},
  });
  assert.deepEqual((await (await list()).json()).result.tools.map(tool => tool.name),
    ['list_domestic_inventory', 'find_copies', 'correct_record_metadata', 'get_xianyu_sync_status', 'show_choices', 'get_operation_receipts']);

  await start('mcp:connect');
  const choice = label => page.getByRole('radio', {name: label});
  await choice(/协助管理/).waitFor();
  await settle(page, ['.consent-card']);
  assert.ok(await choice(/协助管理/).isChecked());
  await page.screenshot({path:join(out,'obi-levels.png'), fullPage:true});
  await heightTransition(page, '.consent-card', true, () => page.getByText('查看连接详情').click());
  await heightTransition(page, '.consent-card', false, () => page.getByText('收起连接详情').click());
  assert.ok(!await page.locator('.access-options').isVisible());
  await heightTransition(page, '.consent-card', true, () => choice(/自定义权限/).check());
  assert.ok(await page.getByRole('checkbox', {name: /同步闲鱼商品/}).isChecked());
  assert.ok(!await page.getByRole('checkbox', {name: /交易入账/}).isChecked());
  await heightTransition(page, '.consent-card', false, () => choice(/仅查看/).check());
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
  await page.getByRole('button', {name:'拒绝'}).click();
  await page.waitForURL(callback + '?**');
  await start('mcp:connect');
  await choice(/协助管理/).waitFor();
  await page.emulateMedia({reducedMotion:'reduce'});
  await choice(/自定义权限/).check();
  assert.equal(await page.locator('.consent-card').evaluate(el => el.getAnimations().length), 0);
  await choice(/协助管理/).check();
  await page.getByRole('button',{name:'允许连接'}).click();
  await page.waitForURL(callback + '?**');
  const grants = async () => (await (await context.request.get(base+'/api/clients')).json()).grants;
  const managed = (await grants()).find(g => g.scopes.includes('listing:sync'));
  assert.ok(managed && !managed.scopes.includes('trading:write'));
  await page.goto(base + '/#settings');
  await page.getByRole('button', {name:'高级',exact:true}).click();
  const panel = page.getByRole('region',{name:'MCP 服务'});
  await panel.locator(':scope > .sg-row').click();
  const member = panel.locator('.mcp-conn').filter({has:page.locator('.mcp-chips',{hasText:'协助管理'})});
  await panel.getByRole('button',{name:/2 个授权/}).click(); // 同一客户端的两次授权收在一组
  await member.locator('.mcp-conn-head').click();
  await member.getByRole('button',{name:'改权限'}).click();
  await member.getByRole('button',{name:/仅查看/}).click();
  await member.getByRole('button',{name:'保存权限'}).click();
  const downgraded = panel.locator('.mcp-conn').filter({has:page.locator('.mcp-chips',{hasText:'仅查看'})});
  await downgraded.waitFor();
  assert.ok(!(await grants()).find(g => g.id === managed.id).scopes.includes('listing:sync'));
  await downgraded.getByRole('button',{name:'撤销授权'}).click();
  await downgraded.getByRole('button',{name:'确认撤销'}).click();
  await downgraded.waitFor({state:'detached'});
  await page.emulateMedia({reducedMotion:'no-preference'});
  const denyState = await start('inventory:read record:correct trading:write');
  await page.getByText('交易入账', {exact: true}).waitFor(); // Existing owner session, new permission decision.
  await page.getByRole('button', {name: '拒绝'}).click();
  await page.waitForURL(callback + '?**');
  const denied = new URL(page.url()).searchParams;
  assert.equal(denied.get('error'), 'access_denied');
  assert.equal(denied.get('state'), denyState);
  assert.equal((await list()).status(), 200);

  await page.goto(base + '/#settings');
  await page.getByRole('button', {name: '高级', exact: true}).click();
  const section = page.getByRole('region', {name: 'MCP 服务'});
  await section.locator(':scope > .sg-row').click(); // MCP 是「扩展」组里的一行，点开在原地展开
  await section.getByText('已连接 · 1').waitFor();
  const guide = section.getByRole('button', {name: '连接方式'});
  await heightTransition(page, '.mcp-guide', true, () => guide.click());
  assert.ok(await section.getByText('claude mcp add --transport http obi', {exact: false}).isVisible());
  await heightTransition(page, '.mcp-guide', false, () => guide.click());
  assert.ok(await section.locator('.mcp-chips i.is-write', {hasText: '自定义权限'}).isVisible());
  const connection = section.locator('.mcp-conn').first();
  await heightTransition(page, '.mcp-conn > .collapse', true, () => connection.locator('.mcp-conn-head').click());
  await heightTransition(page, '.mcp-perms .collapse', true, () => connection.getByRole('button', {name: /^可写/}).click());
  assert.ok(await connection.getByText('更正副本标题和版号').isVisible());
  await connection.getByRole('button', {name: 'localhost'}).or(connection.getByRole('button', {name: '本机'})).click();
  await connection.getByText(callback).waitFor();
  assert.ok(await connection.getByText('允许至撤销').isVisible());
  await checkActivity(page, connection, heightTransition);
  await checkApproval(page, base, section, out);
  await checkIdle(page, base, section, heightTransition, out);
  const add = section.getByRole('button', {name: '+ 签发手工令牌'});
  await heightTransition(page, '.mcp-adding', true, () => add.click());
  await section.getByRole('button', {name: '签发令牌',exact:true}).waitFor();
  await heightTransition(page, '.mcp-adding .mcp-custom', true, () => section.getByRole('button', {name:'自定义权限',exact:true}).click());
  for (const label of ['核对实物版本', '保存上架文案', '账本分析', '买入入账', '管理包裹', '管理销售', '客户与定金']) {
    assert.ok(await section.getByRole('switch', {name: label, exact: true}).isVisible());
  }
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
  await heightTransition(page, '.mcp-adding .mcp-custom', false, () => section.getByRole('button',{name:/仅查看/}).click());
  await heightTransition(page, '.mcp-adding', false, () => section.getByRole('button', {name: '取消'}).click());
  await connection.getByRole('button', {name: '撤销授权'}).click();
  await heightTransition(page, '.mcp-conn-wrap', false, () => connection.getByRole('button', {name: '确认撤销'}).click());
  await section.getByRole('heading', {name: '还没有连接'}).waitFor();
  await page.emulateMedia({reducedMotion: 'reduce'});
  await add.click();
  assert.equal(await page.locator('.mcp-adding').evaluate(el => el.getAnimations().length), 0);
  assert.equal((await list()).status(), 401);
  await page.emulateMedia({reducedMotion: 'no-preference'});
  try {
    await verifyRecordCorrection(page, base, out);
  } finally {
    // Record correction exercises reduced motion. Device approvals sample normal animation frames.
    await page.emulateMedia({reducedMotion: 'no-preference'});
  }
  await verifyDeviceApproval(page, base, heightTransition);
  await verifyWantedEdit(page, base, heightTransition);
  assert.deepEqual(exceptions, []);
  console.log('动态码登录、跨站客户端入口、批准、增权拒绝、网页副本更正及设置撤销通过');
} catch (error) {
  await reportFailure(browser, out, 'oauth');
  throw error;
} finally {
  await browser.close();
}
