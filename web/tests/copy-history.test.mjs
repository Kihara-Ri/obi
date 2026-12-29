// 流转记录：与 iOS 共用 contracts/copy-history.json。每步写成「日期 标题｜明细」，! 已撤销，> 接下来，* 现在这一步。
import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {copyHistory, currentStep} = require(join(output, 'core/copy-history.js'));
const file = new URL('../../contracts/copy-history.json', import.meta.url);
const cases = JSON.parse(readFileSync(file, 'utf8'));

function lines({record, sales, shipments, modules}) {
  const groups = copyHistory(record, sales, shipments, modules), now = currentStep(groups);
  return {now: `${now.date} ${now.brief}`, groups: groups.map(g => ({title: g.title, note: g.note,
    steps: g.steps.map(s => `${s === now ? '*' : ''}${s.undone ? '!' : ''}${s.next ? '>' : ''}${s.date} ${s.title}｜${s.details.join(' · ')}`)}))};
}

if (process.env.UPDATE_CONTRACT) writeFileSync(file, JSON.stringify(cases.map(c => ({...c, expected: lines(c)})), null, 1) + '\n');
else for (const c of cases) test(c.name, () => assert.deepEqual(lines(c), c.expected));

test('售出和运输步骤带上单据编号，点得开', () => {
  const [first, sold] = copyHistory(cases[0].record, cases[0].sales, cases[0].shipments, cases[0].modules);
  assert.deepEqual([first.steps[1].shipmentId, sold.steps[0].saleId], ['p', 'a']);
});
