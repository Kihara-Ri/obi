import {compiledSources} from './helpers/compiled-sources.mjs';
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {join} from 'node:path';
const {output, require} = compiledSources();
const {allocateBatch, batchBody} = require(join(output, 'core/batch-purchases.js'));
test('equal allocation preserves indivisible yen and cents, including zero', () => {
  assert.deepEqual(allocateBatch('1001', 3, 'JPY'), ['334','334','333']);
  assert.deepEqual(allocateBatch('0.02', 3, 'CNY'), ['0.01','0.01','0.00']);
  assert.throws(() => allocateBatch('1.5', 2, 'JPY'));
  assert.throws(() => allocateBatch('-1', 2, 'JPY'));
});
const common = {date:'2026-01-01', location:'Example', currency:'JPY', status:'overseas', order:'EXAMPLE', postage:'101', coupon:'1000', fees:'0.03'};
test('five copies including duplicates, cent-exact totals, append order reference and preserve metadata', () => {
  const rows = [1300,2000,1800,2800,2800].map((price,i) => ({title:'T', price:String(price), currency:'JPY', buyPostage:'0', coupon:'0', fees:'0', releaseInfo:{format:'CD'}, purchaseDraft:'d'+i}));
  const out = batchBody(rows, common);
  assert.equal(out.items.length, 5);
  assert.deepEqual(out.items.map(r=>r.coupon), Array(5).fill('200'));
  assert.deepEqual(out.items.map(r=>r.buyPostage), ['21','20','20','20','20']);
  assert.deepEqual(out.items.map(r=>r.fees), ['0.01','0.01','0.01','0.00','0.00']);
  assert.equal(out.items.reduce((s,r)=>s+Number(r.price)+Number(r.buyPostage)-Number(r.coupon),0),9801);
  assert.equal(out.items[4].purchaseDraft,'d4');
  assert.throws(()=>batchBody([{...rows[0],price:'0'},...rows.slice(1)],common));
  assert.throws(()=>batchBody([rows[0],rows[0]],common));
});
