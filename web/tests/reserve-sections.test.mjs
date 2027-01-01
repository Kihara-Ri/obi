import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {reserveSections} = require(join(output, 'core/reserve-sections.js'));

test('委托清单按状态分段，段内保持原顺序', () => {
  const item = (id, status, recordId) => ({id, status, recordId});
  const result = reserveSections([item('a', 'delivered', 'r0'), item('b', 'wanted'), item('c', 'found', 'r1'),
    item('d', 'found'), item('e', 'wanted'), item('f', 'found', 'r2')], id => ({r1: 'domestic', r2: 'transit'})[id]);
  assert.deepEqual([result.wanted, result.found, result.delivered].map(list => list.map(i => i.id)),
    [['b', 'e'], ['c', 'd', 'f'], ['a']]);
  assert.equal(result.foundNote, '其中 1 张可交付　1 张待入库');
  assert.equal(reserveSections([item('f', 'found', 'r2')], () => 'transit').foundNote, '');
});
