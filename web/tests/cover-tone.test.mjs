// 侧标配色取色：鲜明小色块能被选中、暗封面出深色纸、灰封面出中性顶带、像素太少返回 null。
import assert from 'node:assert/strict';
import {join} from 'node:path';
import {test} from 'node:test';
import {compiledSources} from './helpers/compiled-sources.mjs';

const {output, require} = compiledSources();
const {coverTone, hslHex} = require(join(output, 'core/cover-tone.js'));

/** n 个像素，每段 [count, r, g, b] */
function pixels(...parts) {
  const out = [];
  for (const [count, r, g, b] of parts) for (let i = 0; i < count; i++) out.push(r, g, b, 255);
  return out;
}
const hue = hex => {
  const [r, g, b] = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16));
  return r > g + 40 && r > b + 40 ? 'red' : b > r + 30 && b > g ? 'blue' : 'neutral';
};

test('a small red accent on a dark cover gives a red band on dark paper', () => {
  // 1024 像素的暗封面，红字明暗不一、分散在几个格子里，共 8 个像素
  const tone = coverTone(pixels([1016, 18, 18, 20], [3, 150, 6, 6], [3, 80, 4, 2], [2, 190, 8, 0]));
  assert.equal(tone.dark, true);
  assert.equal(hue(tone.band), 'red');
  assert.ok(parseInt(tone.ink.slice(1, 3), 16) > 180, 'ink is light on dark paper');
});

test('a light cover gives light paper with dark ink and the vivid colour on the band', () => {
  const tone = coverTone(pixels([800, 235, 232, 226], [224, 40, 70, 160]));
  assert.equal(tone.dark, false);
  assert.equal(hue(tone.band), 'blue');
  assert.ok(parseInt(tone.paper.slice(1, 3), 16) > 200);
  assert.ok(parseInt(tone.ink.slice(1, 3), 16) < 70);
});

test('a grey cover gets a neutral band', () => {
  const tone = coverTone(pixels([600, 120, 120, 120], [424, 200, 200, 200]));
  assert.equal(hue(tone.band), 'neutral');
});

test('too few opaque pixels returns null', () => {
  assert.equal(coverTone(pixels([10, 200, 0, 0])), null);
  assert.equal(coverTone([255, 0, 0, 0, 255, 0, 0, 0]), null);
});

test('hslHex converts', () => {
  assert.equal(hslHex(0, 1, .5), '#ff0000');
  assert.equal(hslHex(0, 0, 1), '#ffffff');
});
