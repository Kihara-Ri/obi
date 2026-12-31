import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {byArtist, orderDeposit, openArtistFirst, splitByCustomer, deliveryFor} = require(join(output, 'core/reservations.js'));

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

test('委托定金：旧版整次定金单独返回，逐张定金另算；没定的只数没交付的', () => {
  const it = (status, deposit) => ({id: status + deposit, artist: '', title: '', requirement: '', note: '', status,
    ...(deposit === undefined ? {} : {deposit})});
  const order = {id: 'o', createdAt: '', due: '', note: '', deposit: '95.00',
    items: [it('wanted', '95.00'), it('found', '75.00'), it('found', '50.00'), it('wanted'), it('delivered')]};
  const dep = orderDeposit(order);
  assert.deepEqual(dep, {total: 315, used: 0, unset: 1, legacy: 95});
  assert.equal(dep.total - dep.legacy, 220);
});

test('名字正好是艺人：有别人的同名专辑先不进艺人，结果里有他自己的作品照样进', () => {
  assert.equal(openArtistFirst('Rust in Peace', [{title: 'Rust in Peace', artist: 'Megadeth'}]), false);
  assert.equal(openArtistFirst('kate bush', [{title: 'Kate Bush', artist: 'Viva City'}, {title: 'Hounds of Love', artist: 'Kate Bush'}]), true);
  assert.equal(openArtistFirst('The Cure', [{title: 'Disintegration', artist: 'Cure'}]), true);
  assert.equal(openArtistFirst('boris', []), true);
});

test('库存里选中的按客户分开交付：定金只算选中的几张，混选和多位客户不合成一笔', () => {
  const it = (recordId, deposit, status = 'found') => ({id: 'i' + recordId, artist: '', title: recordId, requirement: '', note: '', status, recordId, deposit});
  const person = (id, items) => ({id, name: id, note: '', createdAt: '', orders: [{id: 'o' + id, createdAt: '', due: '', deposit: '0.00', note: '', items}]});
  const doc = {revision: 1, mine: [it('mine')], people: [
    person('甲', [it('a', '20.00'), it('b', '30.50'), it('c', '9.00', 'delivered')]), person('乙', [it('d', '5.00')])]};
  assert.deepEqual(deliveryFor(doc, ['b', 'a']), {personId: '甲', name: '甲', deposit: '50.50', prices: {a: '20.00', b: '30.50'}, due: {}});
  assert.equal(deliveryFor(doc, ['a']).deposit, '20.00');
  for (const ids of [['a', 'x'], ['a', 'd'], ['x'], ['mine'], ['c'], []]) assert.equal(deliveryFor(doc, ids), undefined);
  const {deliveries, rest} = splitByCustomer(doc, ['d', 'x', 'b', 'mine', 'a']);
  assert.deepEqual(deliveries.map(g => [g.person.id, g.ids]), [['乙', ['d']], ['甲', ['b', 'a']]]);
  assert.deepEqual(rest, ['x', 'mine']);
});

test('交付按定金成交：定好的带出金额，没定或为 0 的要填；还有旧版整次定金的委托不猜单张', () => {
  const it = (recordId, deposit) => ({id: 'i' + recordId, artist: '', title: recordId, requirement: '', note: '', status: 'found', recordId,
    ...(deposit === undefined ? {} : {deposit})});
  const order = (id, deposit, items, extra = {}) => ({id, createdAt: '', due: '', deposit, note: '', items, ...extra});
  const doc = {revision: 1, mine: [], people: [{id: '甲', name: '甲', note: '', createdAt: '', orders: [
    order('一', '0.00', [it('a', '20.00'), it('b'), it('c', '0.00')]), order('二', '95.00', [it('d', '10.00')]),
    order('三', '95.00', [it('e', '8.00')], {depositSaleId: 's'})]}]};
  const d = deliveryFor(doc, ['a', 'b', 'c', 'd', 'e']);
  assert.deepEqual(d.prices, {a: '20.00', e: '8.00'});
  assert.equal(d.deposit, '133.00');
});
