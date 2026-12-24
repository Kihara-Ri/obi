import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';

const {output, require} = compiledSources();
const {customerOf, owedOf, postageShare, progressTotals, saleBadge, shipMates, stageOf} = require(join(output, 'core/sale-progress.js'));
const sale = x => ({id: 'a', status: 'shipping', date: '2026-12-01', gross: '150.00', items: [], ...x});

test('旧单没有进度字段：已发出，按售出日算天数，款项已清', () => {
  assert.equal(stageOf(sale()), 'sent');
  assert.equal(owedOf(sale()), 0);
  assert.equal(saleBadge(sale()).urgent, true);
});

test('等尾款 → 待发货 → 已发出，尾款日到了才提醒', () => {
  const s = sale({awaitingShip: true, deposit: '40.00', due: '2027-02-10'});
  assert.equal(stageOf(s), 'balance');
  assert.equal(owedOf(s), 110);
  assert.deepEqual([saleBadge(s, '2027-02-09').text, saleBadge(s, '2027-02-09').urgent, saleBadge(s, '2027-02-10').urgent], ['等尾款 · 2月10日', false, true]);
  const paid = {...s, balancePaid: '2027-02-10'};
  assert.deepEqual([stageOf(paid), saleBadge(paid).text], ['ship', '待发货']);
  assert.equal(saleBadge({...paid, buyer: {personId: 'p', name: '客户'}}).text, '待合并发货');
});

test('委托交付的定金与客户以委托为准，已发出的仍写还需收', () => {
  const s = sale({reservation: {personId: 'p', name: '客户', deposit: '20.00'}});
  assert.deepEqual([stageOf(s), owedOf(s), customerOf(s).personId], ['sent', 130, 'p']);
});

test('只把同一位客户还没发出的交易列为一起发', () => {
  const mine = {awaitingShip: true, buyer: {personId: 'p', name: '客户'}};
  const list = [sale({id: '1', ...mine}), sale({id: '2', ...mine}), sale({id: '3', awaitingShip: true}), sale({id: '4', buyer: mine.buyer}), sale({id: '5', ...mine, status: 'cancelled'})];
  assert.deepEqual(shipMates(list, 'p', '1').map(s => s.id), ['2']);
  assert.deepEqual(shipMates(list, undefined), []);
});

test('合并发出的运费按张数分，不合并就是自己填的', () => {
  assert.equal(postageShare('20', 1, []), '20');
  assert.equal(postageShare('20', 1, [sale({postage: '10', items: [{}, {}]})]), '10.00');
});

test('统计分阶段计数', () => {
  const t = progressTotals([sale(), sale({awaitingShip: true, deposit: '40', due: '2999-01-01'}), sale({awaitingShip: true})]);
  assert.deepEqual([t.sent, t.ship, t.balance, t.deposit, t.owed, t.due], [1, 1, 1, 40, 110, 0]);
});
