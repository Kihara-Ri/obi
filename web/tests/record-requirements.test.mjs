import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {metadataNeeds, purchaseNeeds, newRecordNeeds, copyRegion, copyObi} = require(join(output, 'core/record-requirements.js'));

const FULL = {title: 'T', artist: 'A', version: '标准塑料盒', packaging: null, obi: '无侧标',
  releaseInfo: {manualRelease: '1', format: 'CD', countryOverride: 'JP'},
  price: '1000', date: '2026-12-01', location: '示例店', status: 'domestic'};
const labels = needs => needs.map(n => n.label);
const ON = {acquisition: true, circulation: true};

test('齐全时不缺项；与服务端同顺序列出缺项', () => {
  assert.deepEqual(newRecordNeeds(FULL, ON), []);
  const empty = {...FULL, title: '', artist: '', version: '', obi: '', price: '', date: '', location: '', status: undefined,
    releaseInfo: {}};
  assert.deepEqual(labels(newRecordNeeds(empty, ON)),
    ['发行版', '介质', '专辑名', '艺人', '地区', '包装', '侧标', '买入金额', '买入日期', '购买渠道', '入库位置']);
});

test('关掉购入记录不要求金额日期渠道；金额 0 算已填', () => {
  assert.deepEqual(newRecordNeeds({...FULL, price: '', date: '', location: ''}, {acquisition: false, circulation: false}), []);
  assert.deepEqual(purchaseNeeds({price: '0', date: '2026-01-01', location: 'x'}), []);
});

test('地区：待核对与数字参考的资料库地区不算；地区待核对（XU）不算；同版多地区算', () => {
  assert.equal(copyRegion({pendingRelease: '1', country: 'US'}), '');
  assert.equal(copyRegion({itunesId: '1', catalogKind: 'digital', country: 'US'}), '');
  assert.equal(copyRegion({countryOverride: 'XU', country: 'JP'}), '');
  assert.equal(copyRegion({musicBrainzReleaseId: 'x', regionCandidates: 'JP / TW'}), 'JP/TW');
  assert.equal(copyRegion({musicBrainzReleaseId: 'x', country: 'JP'}), 'JP');
});

test('数字格式不算实物介质', () => {
  assert.deepEqual(labels(metadataNeeds({...FULL, releaseInfo: {...FULL.releaseInfo, format: 'Digital Media'}})), ['介质']);
});

test('侧标：日版（含同版多地区里有 JP）必须选；其他地区默认无侧标，可改带侧标；地区未定时也要选', () => {
  const ru = {...FULL.releaseInfo, countryOverride: 'RU'};
  assert.equal(copyObi('', ru), '无侧标');
  assert.equal(copyObi('带侧标', ru), '带侧标');
  assert.equal(copyObi('', {...FULL.releaseInfo, countryOverride: 'JP'}), '');
  assert.equal(copyObi('', {musicBrainzReleaseId: 'x', regionCandidates: 'JP / TW'}), '');
  assert.deepEqual(labels(metadataNeeds({...FULL, obi: '', releaseInfo: ru})), []);
  assert.deepEqual(labels(metadataNeeds({...FULL, obi: ''})), ['侧标']);
  assert.deepEqual(labels(metadataNeeds({...FULL, obi: '', releaseInfo: {manualRelease: '1', format: 'CD'}})), ['地区', '侧标']);
});

test('每一项带滚动定位的锚点', () => {
  const needs = newRecordNeeds({...FULL, price: '', location: ''}, ON);
  assert.deepEqual(needs.map(n => n.anchor), ['#f-price', '.shop-field']);
});

test('与 iOS 和服务端共享的录入契约逐例一致', () => {
  const fixture = new URL('../../ios/ObiKit/Tests/ObiEntryTests/Fixtures/record-needs.json', import.meta.url);
  const cases = JSON.parse(readFileSync(fixture, 'utf8'));
  assert.ok(cases.length >= 20);
  for (const c of cases) {
    assert.deepEqual(labels(metadataNeeds(c.record)), c.metadata, c.name);
    assert.deepEqual(labels(purchaseNeeds(c.record)), c.purchase, c.name);
    assert.deepEqual(labels(newRecordNeeds(c.record, c.modules)), c.needs, c.name);
    assert.equal(copyObi(c.record.obi, c.record.releaseInfo), c.wireObi, c.name);
  }
});
