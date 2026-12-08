import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {shownCost, pricing, pricedRecords, stockList, orderList} = require(join(output, 'core/price-list.js'));
const {wrapLines} = require(join(output, 'core/list-ink.js'));
const {jpegPagesToPdf} = require(join(output, 'core/pdf-pages.js'));

const opt = {profit: 50, laborRate: 15, laborFee: 10, showPrice: true, showCost: false, date: '2026-12-08'};
const rec = (id, status, cost, extra = {}) => ({id, status, cost, title: id, artist: 'A', cover: '', releaseInfo: null,
  pressing: '', obi: '', version: '', packaging: '', vinyl: null, ...extra});

test('对外成本 = 成本 + 成本 × 比例 + 固定人工费，进到整元；成本缺失是「待定」不是 0', () => {
  assert.equal(shownCost('100', opt), 125);
  assert.equal(shownCost('183.2', opt), 221);          // 210.68 + 10 = 220.68 → 221
  assert.equal(shownCost('20', {laborRate: 0, laborFee: 0}), 20);   // 浮点尾数不多进一元
  assert.equal(shownCost(null, opt), null);
  assert.equal(shownCost('', opt), null);
});

test('售价 = 对外成本 + 利润，进到整元；手动定价覆盖自动算的', () => {
  assert.deepEqual(pricing({cost: '183.2'}, opt), {own: 183.2, shown: 221, auto: 271, price: 271, custom: false});
  assert.deepEqual(pricing({cost: '100', askPrice: '199.00'}, opt), {own: 100, shown: 125, auto: 175, price: 199, custom: true});
  assert.deepEqual(pricing({cost: null, askPrice: '88'}, opt), {own: null, shown: null, auto: null, price: 88, custom: true});
  assert.equal(pricing({cost: '0.1'}, {profit: 0, laborRate: 0, laborFee: 0}).price, 1);
});

const records = [rec('d1', 'domestic', '100'), rec('d2', 'domestic', null), rec('t1', 'transit', '60'),
  rec('o1', 'overseas', '70'), rec('s1', 'sold', '50'), rec('d3', 'domestic', '90')];
const person = {id: 'p', name: '小林', note: '', createdAt: '', orders: [{id: 'o', createdAt: '', due: '', deposit: '', note: '', items: [
  {id: 'i1', artist: 'A', title: 'd3', requirement: '', note: '', status: 'found', recordId: 'd3', deposit: '20'},
  {id: 'i2', artist: 'A', title: 'o1', requirement: '', note: '', status: 'found', recordId: 'o1'},
  {id: 'i3', artist: 'B', title: 'x', requirement: '要日版', note: '', status: 'wanted', deposit: '30'},
]}]};
const doc = {revision: 1, mine: [], people: [person]};

test('库存清单：国内现货 / 在途 / 海外分段，已被委托占用和已售出的不列', () => {
  const list = stockList(records, doc, opt);
  assert.deepEqual(list.sections.map(s => [s.title, s.rows.map(r => r.key)]),
    [['国内现货', ['d1', 'd2']], ['在途', ['t1']]]);
  assert.deepEqual(list.sections[0].rows.map(r => [r.price, r.cost]), [[175, 125], [null, null]]);
  assert.deepEqual(pricedRecords(records, doc).map(r => r.id), ['d1', 'd2', 't1']);
  assert.deepEqual(pricedRecords(records, doc, person).map(r => r.id), ['d3', 'o1']);
  assert.equal(list.subtitle, '2026-12-08 · 共 3 张');
  assert.deepEqual(list.totals, []);
});

test('没有价格时：库存清单写「询价」，委托清单写「待定」；页脚说明去掉首尾空白', () => {
  assert.deepEqual([stockList(records, doc, {...opt, footer: ' 微信 abc '}).pending, stockList(records, doc, opt).footer], ['询价', '']);
  const order = orderList(person, id => records.find(r => r.id === id), {...opt, footer: '微信 abc'});
  assert.deepEqual([order.pending, order.footer], ['待定', '微信 abc']);
  assert.equal(stockList(records, doc, {...opt, footer: ' 微信 abc '}).footer, '微信 abc');
});

test('委托清单：到货 / 买到 / 还在找三段，合计扣掉这几张的定金，还在找的不算价', () => {
  const list = orderList(person, id => records.find(r => r.id === id), opt);
  assert.deepEqual(list.sections.map(s => [s.title, s.rows.map(r => r.price)]),
    [['已到货', [164]], ['已买到', [141]], ['还在找', [null]]]);
  assert.equal(list.sections[2].rows[0].note, '定金 ¥30');
  assert.deepEqual(list.totals.map(t => [t.label, t.value]),
    [['合计 2 张', '¥305'], ['已付定金', '−¥20'], ['还需支付', '¥285']]);
  assert.deepEqual(orderList(person, id => records.find(r => r.id === id), {...opt, showPrice: false}).totals, []);
});

test('委托清单：成本待补的找到项写「价格待定」，不进合计', () => {
  const noCost = records.map(r => r.id === 'o1' ? {...r, cost: null} : r);
  const list = orderList(person, id => noCost.find(r => r.id === id), opt);
  assert.deepEqual(list.totals.map(t => t.label), ['合计 1 张', '已付定金', '还需支付', '另有 1 张价格待定']);
  assert.equal(list.totals.find(t => t.strong).value, '¥144');
  const asked = noCost.map(r => r.id === 'o1' ? {...r, askPrice: '150'} : r);
  const manual = orderList(person, id => asked.find(r => r.id === id), opt);
  assert.equal(manual.totals.find(t => t.strong).value, '¥294');   // 164 + 150 − 20，手动定价让待定的也能进合计
});

test('PDF 装订：每页一张 JPEG，xref 偏移指向各对象', async () => {
  const jpeg = new Uint8Array([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 0xFF, 0xD9]);
  const blob = jpegPagesToPdf([{jpeg, width: 3, height: 4}, {jpeg, width: 3, height: 4}], {width: 270, height: 480}, '专辑清单');
  const text = Buffer.from(await blob.arrayBuffer()).toString('latin1');
  assert.ok(text.startsWith('%PDF-1.4') && text.endsWith('%%EOF\n'));
  assert.match(text, /\/Count 2 /u);
  const xref = Number(/startxref\n(\d+)/u.exec(text)[1]);
  const offsets = text.slice(xref).split('\n').slice(3, 12).map(line => Number(line.slice(0, 10)));
  offsets.forEach((at, i) => assert.ok(text.startsWith(`${i + 1} 0 obj`, at), `对象 ${i + 1} 的偏移不对`));
});

test('长标题折两行：拉丁文在空格处断，第二行放不下补「…」；中文按字断', () => {
  const m = t => t.length;   // 每个字宽 1
  assert.deepEqual(wrapLines('Red', 10, m), ['Red']);
  assert.deepEqual(wrapLines('In the Court of the Crimson King', 16, m), ['In the Court of', 'the Crimson King']);
  assert.deepEqual(wrapLines('Lift Your Skinny Fists Like Antennas to Heaven', 16, m), ['Lift Your Skinny', 'Fists Like Ante…']);
  assert.deepEqual(wrapLines('夏草が邪魔をする夏草が邪魔をする', 10, m), ['夏草が邪魔をする夏草', 'が邪魔をする']);
});
