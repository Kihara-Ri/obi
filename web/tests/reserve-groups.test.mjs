import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {byArtist} = require(join(output, 'core/reservations.js'));

test('找专辑自动整理：同一艺人排在一起，组按首次出现、组内保持原顺序', () => {
  const items = [
    {artist: 'Megadeth', title: 'Peace Sells'}, {artist: 'Boris', title: 'PINK'},
    {artist: 'megadeth ', title: 'Rust in Peace'}, {artist: 'The Cure', title: 'Disintegration'},
    {artist: 'Cure', title: 'Pornography'}, {artist: '', title: '冷门 A'}, {artist: '', title: '冷门 B'},
  ];
  const groups = byArtist(items);
  assert.deepEqual(groups.map(g => [g.artist, g.items.map(i => i.title)]), [
    ['Megadeth', ['Peace Sells', 'Rust in Peace']], ['Boris', ['PINK']],
    ['The Cure', ['Disintegration', 'Pornography']], ['', ['冷门 A']], ['', ['冷门 B']],
  ]);
});
