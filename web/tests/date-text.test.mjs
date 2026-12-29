// 界面日期写法：今年省略年份，跨年写全；认不出的原样显示。
import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {dayText, localIso, momentText} = require(join(output, 'core/format.js'));

test('dates read as month and day, with the year only when it is not this year', () => {
  assert.equal(dayText('2026-12-05', '2026-12-29'), '12月5日');
  assert.equal(dayText('2025-12-05', '2026-01-02'), '2025年12月5日');
  assert.equal(dayText('2027-01-03', '2026-12-29'), '2027年1月3日');
  assert.equal(dayText('2026-12-05T09:30:00', '2026-12-29'), '12月5日');
  assert.deepEqual([dayText(''), dayText(null), dayText('1994-04')], ['', '', '1994-04']);
});

test('moments drop seconds and local timestamps survive the round trip', () => {
  assert.equal(momentText('2026-12-05T09:30:12', '2026-12-29'), '12月5日 09:30');
  assert.equal(momentText('2026-12-05 09:30', '2027-01-01'), '2026年12月5日 09:30');
  assert.equal(momentText('2026-12-05', '2026-12-29'), '12月5日');
  assert.equal(momentText(undefined), '');
  assert.equal(localIso(new Date(2026, 11, 5, 9, 30).getTime() / 1000), '2026-12-05T09:30');
});
