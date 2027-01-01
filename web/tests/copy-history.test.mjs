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
    steps: g.steps.map(s => `${s === now ? '*' : ''}${s.undone ? '!' : ''}${s.next ? '>' : ''}${s.date} ${s.title}｜${s.details.join('　')}`)}))};
}

if (process.env.UPDATE_CONTRACT) writeFileSync(file, JSON.stringify(cases.map(c => ({...c, expected: lines(c)})), null, 1) + '\n');
else for (const c of cases) test(c.name, () => assert.deepEqual(lines(c), c.expected));

test('售出和运输步骤带上单据编号，点得开', () => {
  const [first, sold] = copyHistory(cases[0].record, cases[0].sales, cases[0].shipments, cases[0].modules);
  assert.deepEqual([first.steps[1].shipmentId, sold.steps[0].saleId], ['p', 'a']);
});

const {historyIntervals} = require(join(output, 'core/copy-history.js'));
test('相邻有效步骤跨卡片等比，不计撤销和预告', () => {
  const step = (date, extra = {}) => ({date, title: '买入', ...extra});
  const groups = [{steps: [step('2026-12-16'), step('2026-12-17', {kind: 'send', shipmentId: 's'}),
    step('2026-12-19', {undone: true}), step('2026-12-28', {kind: 'arrive', shipmentId: 's', title: '到国内'})]},
    {steps: [step('2026-12-29'), step('2026-12-29'), step('', {next: true})]}];
  const gaps = [...historyIntervals(groups).values()];
  assert.deepEqual(gaps.map(g => g.length), [10, 110, 10, 0]);
  assert.deepEqual(gaps.map(g => g.label), ['买入后 1 天', '路上 11 天', '到国内后 1 天', '买入当天']);
});
test('日期缺失、无效、倒序不计时，跨闰日按自然日', () => {
  const steps = ['2024-03-02', '2024-02-28', '2024-03-01', '', '2024-02-30', '2024-03-04']
    .map(date => ({date, title: '录入'}));
  assert.deepEqual([...historyIntervals([{steps}]).values()].map(g => g.days), [2]);
});

test('等待状态各自按实际起算日计算，不填入完成日期', () => {
  const waitLabel = (step, today) => historyIntervals([{steps: [step]}], today).get(step)?.label ?? '';
  const waiting = cases.flatMap(({record, sales, shipments, modules}) =>
    copyHistory(record, sales, shipments, modules).flatMap(g => g.steps.filter(s => s.next)));
  assert.deepEqual(waiting.map(s => s.waitingSince), ['2026-12-21','2026-09-01','2026-10-02','2026-12-01','2026-12-02']);
  assert.equal(waiting[0].date, '');
  assert.equal(waitLabel(waiting[0], '2026-12-20'), '');
  assert.equal(waitLabel(waiting[0], '2026-12-21'), '今天开始');
  assert.equal(waitLabel(waiting[0], '2026-12-24'), '已等 3 天');
  assert.equal(waitLabel(waiting[0], '2027-01-01'), '已等 11 天');
  assert.equal(waitLabel({next:true, waitingSince:'2026-02-30'}, '2026-03-01'), '');
});

test('等待虚线和完成实线共用比例尺，等待不作为下一个步骤的起点', () => {
  const steps = [{title:'买入', date:'2026-12-01'}, {title:'海外发出', date:'2026-12-12'},
    {next:true, waitingSince:'2026-12-12'}, {title:'上架', date:'2026-12-13'}];
  const lengths = date => [...historyIntervals([{steps}], date).values()].map(g => g.length);
  assert.deepEqual(lengths('2026-12-12'), [110, 0, 10]);
  assert.deepEqual(lengths('2026-12-15'), [110, 30, 10]);
  assert.deepEqual(lengths('2027-01-09'), [44, 112, 4]);
});

test('买入到最近一次有效售出，退回后仍按最初买入日计算', () => {
  const {holdingDuration} = require(join(output, 'core/copy-history.js'));
  const {record, sales, shipments, modules} = cases[0];
  const groups = copyHistory(record, [...sales, {...sales[0], status: 'cancelled', date: '2026-12-22'}], shipments, modules);
  const duration = (r, date = '2027-01-02') => holdingDuration(r, groups, date);
  assert.deepEqual(duration(record), {purchase: '2026-08-15', sale: '2026-12-20', days: 127});
  assert.equal(duration({...record, status:'sold', date:'2026-12-20'}).days, 0);
  const stock = {...record, status: 'domestic'};
  const returned = copyHistory(stock, [sales[1]], shipments, modules);
  assert.equal(holdingDuration(stock, returned, '2026-12-21').days, 128);
  assert.equal(duration({...stock, date:'2024-02-28'}, '2024-03-01').days, 2);
  assert.equal(duration({...stock, date:''}), null);
  assert.equal(duration({...record, date:'2026-12-21'}), null);
  assert.equal(duration({...stock, status:'trash'}), null);
  assert.equal(holdingDuration(record, [], '2027-01-02'), null);
});
