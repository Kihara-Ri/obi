import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {searchScore} = require(join(output, 'core/search.js'));
const rec = (label, title = 'Spiderland') => ({title, artist: 'Slint', label, storage: '', location: '', note: ''});

test('完整编号只找这一张，不按模糊容错带出同批其他张', () => {
  const [a, b, c] = [rec('261209-03'), rec('261209-01'), rec(undefined)];
  assert.ok(searchScore(a, '261209-03') > 0);
  assert.equal(searchScore(b, '261209-03'), 0);
  assert.equal(searchScore(c, '261209-03'), 0);
  assert.ok(searchScore(rec('261209B-07'), '261209b07') > 0);
});

test('只输批次号时列出整批，名字照常能搜', () => {
  assert.ok(searchScore(rec('261209-01'), '261209') > 0);
  assert.ok(searchScore(rec('261209-02'), '261209') > 0);
  assert.ok(searchScore(rec('261209-01'), 'spiderland') > 0);
});
