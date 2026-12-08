import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const F = require(join(output, 'core/release-flow.js'));
const {FLOW_START, flowStep, manualOffered, flowPhase, flowStatus, outcomeOf, failureOf, entryKindOf, entryFlags, failedSources} = F;

const run = (events, flow = FLOW_START) => events.reduce(flowStep, flow);
const miss = kind => ({type: 'result', kind, outcome: {kind: 'none', note: ''}});

test('必须先查：没查过不开放手动录入，连续两次没结果才开放', () => {
  assert.equal(manualOffered(FLOW_START, false), false);
  const once = run([{type: 'start', kind: 'barcode', query: '4988'}, miss('barcode')]);
  assert.equal(once.attempts, 1);
  assert.equal(manualOffered(once, false), false);
  assert.match(flowStatus(once, false), /试试唱片编号/);
  const twice = run([{type: 'start', kind: 'catalog', query: 'SRCL-1'}, miss('catalog')], once);
  assert.equal(manualOffered(twice, false), true);
  assert.match(flowStatus(twice, false), /可以手动录入/);
});

test('同一号码再查一次也计数，不会卡在原地', () => {
  const flow = run([{type: 'start', kind: 'barcode', query: '1'}, miss('barcode'), {type: 'start', kind: 'barcode', query: '1'}, miss('barcode')]);
  assert.equal(manualOffered(flow, false), true);
});

test('格式不对不算一次查询；没网直接开放（只能按待核对）', () => {
  const flow = run([{type: 'result', kind: 'barcode', outcome: {kind: 'invalid', message: '条码校验位不对'}}]);
  assert.equal(flow.attempts, 0);
  assert.equal(flowStatus(flow, false), '条码校验位不对');
  assert.equal(manualOffered(FLOW_START, true), true);
  assert.match(flowStatus(FLOW_START, true), /没有网络/);
});

test('重试中显示第几次，暂不可用计入次数', () => {
  const retrying = run([{type: 'start', kind: 'barcode', query: '1'}, {type: 'retry', kind: 'barcode', retry: 1}]);
  assert.equal(flowStatus(retrying, false), '资料库没有答复，第 2 次重试…');
  const down = flowStep(retrying, {type: 'result', kind: 'barcode', outcome: {kind: 'unavailable', note: ''}});
  assert.equal(down.attempts, 1);
  assert.equal(flowStatus(down, false), '资料库暂时不可用');
});

test('一次请求的归类：有候选算找到，没有候选且有来源出错按暂不可用', () => {
  const mb = {id: 'musicbrainz:1', releaseInfo: {musicBrainzReleaseId: '1', format: 'CD'}};
  assert.deepEqual(outcomeOf([mb, mb], {musicbrainz: 'found', discogs: 'none'}), {kind: 'found', count: 2, note: '', lead: '找到'});
  assert.equal(outcomeOf([mb], {local: 'found'}).lead, '本地已确认');
  assert.equal(outcomeOf([], {musicbrainz: 'none', discogs: 'Discogs 暂时不可用'}).kind, 'unavailable');
  assert.equal(outcomeOf([], {musicbrainz: 'none'}).kind, 'none');
  assert.equal(failureOf(Object.assign(new Error('发行资料库暂时不可用，请稍后重试'), {status: 400}), false).kind, 'unavailable');
  assert.equal(failureOf(new Error('网络连接中断'), false).kind, 'unavailable');
  assert.equal(failureOf(Object.assign(new Error('唱片编号包含不支持的字符'), {status: 400}), false).kind, 'invalid');
  assert.equal(failureOf(new Error('x'), true).note, '查询超时');
});

test('来源原因已带名字时不重复（修「Discogs：Discogs 暂时不可用」）', () => {
  assert.equal(failedSources({discogs: 'Discogs 暂时不可用', musicbrainz: '20 秒内没有答复，已跳过', itunes: 'none'}),
    'Discogs 暂时不可用；MusicBrainz：20 秒内没有答复，已跳过');
});

test('阶段：检索 / 选版本优先，其次手动录入与已绑定', () => {
  const searching = run([{type: 'start', kind: 'barcode', query: '1'}]);
  assert.equal(flowPhase(searching, {pendingRelease: '1'}), 'searching');
  assert.equal(flowPhase(FLOW_START, {pendingRelease: '1'}), 'entry');
  assert.equal(flowPhase(FLOW_START, {musicBrainzReleaseId: 'x', format: 'CD'}), 'bound');
  assert.equal(flowPhase(FLOW_START, {}), 'idle');
});

test('手动类型：三种标记互斥，数字参考按待核对', () => {
  assert.equal(entryKindOf({...entryFlags('unofficial')}), 'unofficial');
  assert.equal(entryKindOf({...entryFlags('manual')}), 'manual');
  assert.equal(entryKindOf({...entryFlags('pending')}), 'pending');
  assert.equal(entryKindOf({itunesId: '1', catalogKind: 'digital'}), 'pending');
  assert.equal(entryKindOf({musicBrainzReleaseId: 'x', format: 'CD'}), null);
});
