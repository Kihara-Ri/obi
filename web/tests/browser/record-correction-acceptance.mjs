// 从已登录的库存详情进入更正，验证抽屉切页与精确保存。
import assert from 'node:assert/strict';
import {join} from 'node:path';
import {settle} from './acceptance-kit.mjs';

const formSelector = '#record-correction-form';

async function correctionMotion(page, forward, action) {
  const samples = page.waitForFunction(({formSelector, forward}) => {
    const layer = document.querySelector(formSelector)?.closest('.drawer-page');
    if (!layer || layer.classList.contains('is-leaving') === forward) return false;
    const move = layer.getAnimations().find(a => a.playState === 'running' && a.effect.getKeyframes()[0].transform);
    if (!move) return false;
    const drawer = layer.closest('.drawer');
    const at = move.currentTime;
    const {duration} = move.effect.getTiming();
    move.pause();
    const frames = [0, duration / 2, duration - .1].map(time => {
      move.currentTime = time;
      const {width, height} = drawer.getBoundingClientRect();
      return {x: layer.getBoundingClientRect().x, width, height, radius: getComputedStyle(drawer).borderRadius};
    });
    move.currentTime = at;
    move.play();
    return frames;
  }, {formSelector, forward});
  const [collected] = await Promise.all([samples, action()]);
  const [start, middle, end] = await collected.jsonValue();
  assert.ok(forward ? start.x > middle.x && middle.x > end.x : start.x < middle.x && middle.x < end.x);
  const geometry = ({width, height, radius}) => [width, height, radius];
  assert.deepEqual(geometry(start), geometry(middle));
  assert.deepEqual(geometry(middle), geometry(end));
  await settle(page, ['.drawer', '.drawer-page:not(.is-covered)']);
}

export async function verifyRecordCorrection(page, base, out) {
  const consoleErrors = [];
  page.on('console', message => {if (message.type() === 'error') consoleErrors.push(message.text());});
  const state = async () => {
    const response = await page.request.get(base + '/api/state');
    assert.equal(response.status(), 200);
    return response.json();
  };
  const before = await state();
  const old = before.records.find(r => r.xianyuItemId === '1004');
  assert.ok(old?.listed && old.photoCount > 0);
  await page.goto(base + '/#overseas');
  await page.getByRole('button', {name: old.title, exact: true}).click();
  await page.getByRole('button', {name: '管理', exact: true}).click();
  await settle(page, ['.drawer', '.detail-page']);
  const open = page.getByRole('button', {name: '更正标题和版号', exact: true});
  const back = page.getByRole('button', {name: '返回管理', exact: true});
  const form = page.locator(formSelector);
  const save = form.getByRole('button', {name: '保存'});
  await correctionMotion(page, true, () => open.click());
  assert.equal(await save.isDisabled(), true);
  await correctionMotion(page, false, () => back.click());
  assert.equal(await form.count(), 0);
  await page.emulateMedia({reducedMotion: 'reduce'});
  await open.click();
  assert.equal(await form.evaluate(element => element.closest('.drawer-page').getAnimations().some(
    animation => animation.effect.getKeyframes().some(frame => 'transform' in frame))), false);
  await settle(page, ['.drawer', formSelector]);

  async function enter(label, text) {
    await form.getByLabel(label, {exact: true}).click();
    await form.getByLabel(label, {exact: true}).fill(text);
  }
  const POLLED = new Set(['/api/plugins/album-engine', '/api/twins']);
  const requests = [];
  const observe = request => {
    const url = new URL(request.url());
    // 引擎状态和数字实体每 8 秒轮询一次，与保存无关；只看保存是否额外拉了别的接口
    if (url.origin === base && url.pathname.startsWith('/api/') && !POLLED.has(url.pathname)) requests.push(url.pathname);
  };
  page.on('request', observe);
  const title = '示例更正 · 实物副本';
  const catalogNumber = 'SAMPLE-1004';
  await enter('专辑名', title);
  await enter('唱片编号', catalogNumber);
  await page.screenshot({path: join(out, 'record-correction.png')});
  const [saved] = await Promise.all([
    page.waitForResponse(response => response.url() === base + '/api/records/correction'), save.click(),
  ]);
  assert.equal(saved.status(), 200);
  assert.deepEqual(saved.request().postDataJSON(), {id: old.id, revision: old.revision, title, catalogNumber});
  await page.getByRole('heading', {name: '管理', exact: true}).waitFor();
  await page.getByText('副本资料已更正', {exact: true}).waitFor();
  await settle(page, ['.drawer', '.detail-page']);
  page.off('request', observe);
  assert.deepEqual(requests, ['/api/records/correction']);
  assert.ok(await page.locator('.drawer').getByText('已上架', {exact: true}).filter({visible: true}).first().isVisible(), '更正后详情仍显示已上架');
  await open.click();
  assert.equal(await form.getByLabel('专辑名', {exact: true}).inputValue(), title);
  assert.equal(await form.getByLabel('唱片编号', {exact: true}).inputValue(), catalogNumber);
  await back.click();

  const after = await state();
  const byId = records => records.toSorted((a, b) => a.id.localeCompare(b.id));
  assert.deepEqual(byId(after.records), byId(before.records.map(record => record.id === old.id
    ? {...old, title, releaseInfo: {...old.releaseInfo, catalogNumber}, revision: old.revision + 1} : record)));
  assert.deepEqual(after.sales, before.sales);
  assert.deepEqual(after.shipments, before.shipments);
  assert.equal(after.audit.at(-1).action, '更正副本资料');
  assert.deepEqual(consoleErrors, []);
}
