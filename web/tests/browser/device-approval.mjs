// The loopback acceptance server cannot mint HTTPS grants. Exercise real pages with a fixture response.
import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import {settle} from './acceptance-kit.mjs';

export async function verifyDeviceApproval(page, base, heightTransition) {
  const api = base + '/api/oauth/device';
  const handle = randomBytes(32).toString('base64url');
  const csrf = randomBytes(32).toString('hex');
  const url = base + '/oauth/consent#device=' + handle;
  const decisions = [];
  const detail = {name: 'Codex · Mac 委托适配器', userCode: 'ABCD-1234', csrf,
    expiresAt: Math.floor(Date.now() / 1000) + 600, onceSeconds: 900, renewable: true,
    scopes: [{id: 'reserve:read', label: '查委托', effect: '含客户称呼'},
      {id: 'catalog:read', label: '查公开目录', effect: '查作品和版本'},
      {id: 'reserve:add', label: '添加委托专辑', effect: '可添加专辑', write: true},
      {id: 'reserve:edit', label: '提交委托修改建议', effect: '需另行确认', write: true}]};
  await page.route(api, async route => {
    const body = route.request().postDataJSON();
    assert.equal(body.request, handle);
    if (body.decision) {
      assert.equal(body.csrf, csrf);
      decisions.push(body.decision);
    }
    await route.fulfill({json: body.decision ? {decision: body.decision} : detail});
  });
  try {
    await page.goto(url);
    await page.getByText(detail.userCode).waitFor();
    await settle(page, ['.consent-card']);
    for (const width of [320, 430, 390]) {
      await page.setViewportSize({width, height: 844});
      assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    }
    assert.ok(await page.getByRole('radio', {name: /仅本次/}).isChecked());
    await page.getByRole('radio', {name: /允许至撤销/}).check();
    await heightTransition(page, '.consent-card', false, () => page.getByText('核对一致，允许').click());
    await page.getByText(/已允许/).waitFor();
    assert.equal(new URL(page.url()).hash, '');
    await page.emulateMedia({reducedMotion: 'reduce'});
    await page.goto(base + '/login');
    await page.goto(url);
    await page.getByText('拒绝', {exact: true}).click();
    await page.getByText(/已拒绝/).waitFor();
    assert.equal(await page.locator('.consent-card').evaluate(el => el.getAnimations().length), 0);
    assert.deepEqual(decisions, ['remember', 'deny']);
  } finally {
    await page.unroute(api);
    await page.emulateMedia({reducedMotion: 'no-preference'});
  }
}

export async function verifyWantedEdit(page, base, heightTransition) {
  const api = base + '/api/oauth/wanted-edit';
  const handle = randomBytes(32).toString('base64url');
  const csrf = randomBytes(32).toString('hex');
  const url = base + '/oauth/consent#edit=' + handle;
  const decisions = [];
  const diff = {id: '1'.repeat(32), orderId: '2'.repeat(32), artist: '样本艺人', title: '样本作品',
    name: '样本客户', before: {note: '原值'}, after: {note: '用户明确指定的文字'}};
  await page.route(api, async route => {
    const body = route.request().postDataJSON();
    assert.equal(body.request, handle);
    if (body.decision) {
      assert.equal(body.csrf, csrf);
      decisions.push(body.decision);
    }
    await route.fulfill({json: body.decision ? {decision: body.decision} : {name: '样本客户端', csrf, diff}});
  });
  try {
    await page.goto(base + '/login');
    await heightTransition(page, '.consent-card', true, () => page.goto(url));
    await page.getByText(/原值.*用户明确指定的文字/).waitFor();
    assert.equal(await page.getByRole('radio').count(), 0);
    for (const width of [320, 430, 390]) {
      await page.setViewportSize({width, height: 844});
      assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    }
    await heightTransition(page, '.consent-card', false, () => page.getByRole('button', {name: '确认修改'}).click());
    await page.getByText('已保存修改。').waitFor();
    await page.emulateMedia({reducedMotion: 'reduce'});
    await page.goto(base + '/login');
    await page.goto(url);
    await page.getByRole('button', {name: '拒绝'}).click();
    await page.getByText('已拒绝修改。').waitFor();
    assert.equal(await page.locator('.consent-card').evaluate(el => el.getAnimations().length), 0);
    assert.deepEqual(decisions, ['once', 'deny']);
  } finally {
    await page.unroute(api);
    await page.emulateMedia({reducedMotion: 'no-preference'});
  }
}
