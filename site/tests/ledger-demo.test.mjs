// 穷举采购数量、费用与合寄运费，核对每张的分摊和交易净额。
import assert from 'node:assert/strict';
import { canChange, controls, example, initial, money, receipt } from '../src/lib/ledger-demo.ts';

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
  assert.equal(sale.text.info1, b + ' 张  运费 ' + money(postage - sale.shipA));
  const order = example('小林','One Last Kiss','one-last-kiss.png');
  order.values.splice(0, 5, ...values);
  const linked = receipt(order);
  assert.equal(linked.soldCost, copies[0] + copies[a]);
  assert.equal(linked.due, 7000);
  assert.equal(linked.profit, 22800 - postage - copies[0] - copies[a]);
  assert.equal(linked.shipA, postage / 2);
  cases++;
}
function visit(values) {
  const c = controls.slice(0, 5)[values.length];
  if (!c) return check(values);
  for (let v = c.min; v <= c.max; v += c.step) visit([...values, v]);
}
visit([]);
console.log('✓ 采购与交易演示通过', cases, '组金额检查');

const request = example('小林', 'Meddle', 'meddle.png');
request.order.offer = 1;
request.values[5] = 10500;
request.values[6] = 4000;
assert.equal(receipt(request).due, 6500);
assert.equal(receipt(request).profit, 5234);
assert.equal(receipt(request).cost - receipt(request).soldCost, 7734);
request.values[5] = request.values[6] = 10000;
assert.equal(canChange(request, 6, 1), false);
assert.equal(canChange(request, 5, -1), false);
request.stage = 1;
assert.equal(receipt(request).text.state, '待发货');
assert.equal(receipt(request).text.status, '已交付');
assert.equal(receipt(request).due, 0);

// 不能用同名库存或售出记录代替委托实物。编号和侧标都要匹配。
import { checkEdition, sampleId } from '../src/lib/ledger-demo.ts';
import { readFileSync } from 'node:fs';
const covers = JSON.parse(readFileSync(new URL('../src/covers.json', import.meta.url))).covers;
assert.equal(new Set(covers.map(c => sampleId(c.file))).size, covers.length);
for (const r of covers) for (const offer of [0,1]) {
  const d = example('小林',r.title,r.file);
  const o = d.order;
  o.offer = offer;
  assert.ok(checkEdition(o));
  o.scan.scanned = true;
  for (const disc of [0,1,2]) for (const version of [-1,0,1]) for (const obi of [-1,0,1,2]) {
    Object.assign(o.scan,{disc,version,obi});
    const matches = !disc && version === sampleId(r.file) % 2 && obi === 1 - offer;
    assert.equal(!checkEdition(o),matches);
  }
}
console.log('✓ 逛店查重和核版候选检查通过');
