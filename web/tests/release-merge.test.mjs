import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';
import {compiledSources} from './helpers/compiled-sources.mjs';

const {output, require} = compiledSources();
const {collapseSame} = require(join(output, 'core/release-merge.js'));
const {outcomeOf, flowStatus, flowStep, FLOW_START} = require(join(output, 'core/release-flow.js'));

const cand = (id, country, releaseDate, extra = {}) => ({id, title: 'The Division Bell', artist: 'Pink Floyd',
  identifierMatch: true, url: 'https://musicbrainz.org/release/' + id, releaseInfo: {barcode: '0074646420027',
    catalogNumber: 'CK 64200', label: 'Columbia', format: 'CD', country, releaseDate, ...extra}});

test('同地区、日期一粗一细的两条合成一张，显示信息更全的那条，日期取更细的', () => {
  const list = collapseSame([cand('a', 'US', '1994-04'), cand('b', 'US', '1994-04-05', {packaging: 'Jewel Case'}), cand('c', 'CA', '1994-04')]);
  assert.deepEqual(list.map(c => c.id), ['b', 'c']);
  assert.equal(list[0].folded, 1);
  assert.equal(list[0].releaseInfo.releaseDate, '1994-04-05');
  assert.deepEqual(list[0].alsoIn.map(r => r.id), ['a']);
});

test('少的一条并进多的一条，空项补上；有矛盾不合并', () => {
  const [one] = collapseSame([cand('a', 'US', '1994', {catalogNumber: ''}), cand('b', 'US', '', {packaging: 'Jewel Case'})]);
  assert.equal(one.releaseInfo.releaseDate, '1994');
  assert.equal(one.releaseInfo.packaging, 'Jewel Case');
  assert.equal(one.releaseInfo.catalogNumber, 'CK 64200');
  assert.equal(collapseSame([cand('a', 'US', '1994'), cand('b', 'US', '1994', {label: 'Sony'})]).length, 2);
  assert.equal(collapseSame([cand('a', 'US', '1994-04'), cand('b', 'US', '1994-05')]).length, 2);
});

test('没写地区、能并进两组时不合并', () => {
  const list = collapseSame([cand('us', 'US', '1994'), cand('ca', 'CA', '1994'), cand('x', '', '1994')]);
  assert.deepEqual(list.map(c => c.id), ['us', 'ca', 'x']);
});

test('数目按卡片算：只差地区的一组算一张；附注只写资料库名', () => {
  const list = collapseSame([cand('a', 'US', '1994-04'), cand('b', 'US', '1994-04-05'), cand('c', 'CA', '1994-04'), cand('d', 'GB', '1994-03-28'),
    cand('e', 'JP', '1994-04-20', {catalogNumber: 'SRCS 7300', barcode: '4988009730025'})]);
  const outcome = outcomeOf(list, {musicbrainz: 'found', discogs: 'Discogs 暂时不可用'});
  assert.equal(outcome.count, 2);
  const flow = flowStep(FLOW_START, {type: 'result', kind: 'barcode', outcome});
  assert.equal(flowStatus(flow, false), '找到 2 个版本，请选择 · Discogs 没连上');
});
