// 穷举采购数量、费用与合寄运费，核对每张的分摊和交易净额。
import assert from 'node:assert/strict';
import { canChange, controls, initial, money, receipt } from '../src/lib/ledger-demo.ts';

const d = initial();
assert.equal(receipt(d).text.buy0, '实付 ¥134.67');
assert.equal(receipt(d).text.buy1, '实付 ¥91.33');
for (let stage = 0; stage <= 4; stage++) {
  d.stage = stage;
  assert.equal(canChange(d, 0, 1), stage === 0);
  assert.equal(canChange(d, 4, 1), stage < 3);
  assert.equal(receipt(d).text.state, ['待收尾款', '待收尾款', '待发货', '已合寄', '已到账'][stage]);
}
let cases = 0;
function check(values) {
  const [a, b, discount, freight, postage] = values;
  const sale = receipt({ values, stage: 4 });
  const copies = Array.from({ length: a + b }, (_, i) => i < a ? 6800 : 9200);
  for (const [v, sign] of [[discount, -1], [freight, 1]]) {
    for (let i = 0; i < v; i++) copies[i % copies.length] += sign;
  }
  const first = copies.slice(0, a).reduce((x, y) => x + y);
  assert.equal(sale.costA, first);
  assert.equal(sale.cost, 6800 * a + 9200 * b + freight - discount);
  assert.equal(sale.due + 3000 + 12800 * b, sale.gross);
  assert.equal(sale.shipA, Math.round(postage * a / (a + b)));
  assert.equal(sale.net, sale.gross - postage);
  assert.equal(sale.profit, sale.net - sale.cost);
  assert.equal(sale.text.info1, b + ' 张 · 运费 ' + money(postage - sale.shipA));
  cases++;
}
function visit(values) {
  const c = controls[values.length];
  if (!c) return check(values);
  for (let v = c.min; v <= c.max; v += c.step) visit([...values, v]);
}
visit([]);
console.log('✓ 采购与交易演示通过', cases, '组金额检查');
