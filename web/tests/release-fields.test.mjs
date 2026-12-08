import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const f = require(join(output, 'core/release-fields.js'));

test('release date keeps the MusicBrainz shape and clamps the day', () => {
  assert.deepEqual(f.parseReleaseDate('1999-11-20'), {y: '1999', m: '11', d: '20'});
  assert.deepEqual(f.parseReleaseDate('1994-4'), {y: '1994', m: '04', d: ''});
  assert.equal(f.formatReleaseDate({y: '1994', m: '', d: '05'}), '1994');
  assert.equal(f.formatReleaseDate({y: '2023', m: '02', d: '31'}), '2023-02-28');
  assert.equal(f.releaseDateText('1994-04'), '1994 年 4 月');
});

test('edition text becomes known tags plus extra, joined with 、', () => {
  const p = f.parseEdition('Promo, Reissue, Remastered, SHM-CD');
  assert.deepEqual(p, {tags: ['再版', '重制', '宣传盘'], extra: 'SHM-CD'});
  assert.equal(f.joinEdition(['宣传盘', '初回限定'], 'SHM-CD'), '初回限定、宣传盘、SHM-CD');
});

test('disc count only accepts 1 to 20', () => {
  assert.equal(f.discCountOf('2'), 2);
  assert.equal(f.discCountOf('0'), 0);
  assert.equal(f.discCountOf('x'), 0);
});
