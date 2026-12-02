import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {workOwnership} = require(join(output, 'core/work-ownership.js'));

const work = (mbid, title) => ({mbid, title, firstReleaseDate: null, primaryType: 'Album', secondaryTypes: [],
  category: 'album', artistMbids: [], sourceUrl: ''});
const rec = (id, title, status = 'domestic') => ({id, title, status, cover: '', version: '', pressing: '', obi: ''});
const link = (rg, state) => ({releaseGroupMbid: rg, artistMbid: 'a', state});

const works = [work('w1', 'Meddle'), work('w2', 'Animals'), work('w3', 'The Wall'), work('w4', 'Live'), work('w5', 'Live')];

test('发行版或手动确认的对应算已收藏；全部售出为曾收藏', () => {
  const v = workOwnership(works, [rec('a', 'Meddle'), rec('b', 'x'), rec('c', 'The Wall', 'sold')],
    {a: link('w1', 'release'), b: link('w1', 'confirmed'), c: link('w3', 'confirmed')}, true);
  assert.equal(v.byWork.get('w1').status, 'owned');
  assert.equal(v.byWork.get('w1').copies.length, 2);
  assert.equal(v.byWork.get('w3').status, 'was');
  assert.equal(v.ownedWorks, 2);
  assert.deepEqual(v.unlinked, []);
});

test('标题只提出待确认：唯一同名才挂，同名多部作品不猜', () => {
  const v = workOwnership(works, [rec('a', ' animals '), rec('b', 'Live'), rec('c', '别的')], {}, true, {a: 'unmatched'});
  assert.equal(v.byWork.get('w2').status, 'pending');
  assert.deepEqual(v.byWork.get('w2').pending.map(p => [p.record.id, p.changed, p.check]), [['a', false, 'unmatched']]);
  assert.equal(v.byWork.get('w4').status, 'none');
  assert.equal(v.byWork.get('w5').status, 'none');
  assert.equal(v.pendingWorks, 1);
  assert.deepEqual(v.unlinked.map(r => r.id), ['a', 'b', 'c']);
});

test('改名后的旧关联挂回原作品待重新确认，不再按标题另挂', () => {
  const v = workOwnership(works, [rec('a', 'Animals')], {a: link('w1', 'stale')}, true);
  assert.equal(v.byWork.get('w1').status, 'pending');
  assert.equal(v.byWork.get('w1').pending[0].changed, true);
  assert.equal(v.byWork.get('w2').status, 'none');
});

test('已收藏作品上的另一张无发行版副本仍待确认；对应到目录外的副本目录读完才算未关联', () => {
  const v = workOwnership(works, [rec('a', 'Meddle'), rec('b', 'Meddle'), rec('c', 'Comp')],
    {a: link('w1', 'release'), c: link('zz', 'release')}, false);
  assert.equal(v.byWork.get('w1').status, 'owned');
  assert.deepEqual(v.byWork.get('w1').pending.map(p => p.record.id), ['b']);
  assert.equal(v.pendingWorks, 1);
  assert.deepEqual(v.unlinked.map(r => r.id), ['b']);
  const done = workOwnership(works, [rec('c', 'Comp')], {c: link('zz', 'release')}, true);
  assert.deepEqual(done.unlinked.map(r => r.id), ['c']);
});
