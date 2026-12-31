// 公开演示只使用固定封面和虚构人民币金额。所有运算使用整数分。
export const records = [
  { title: 'One Last Kiss', cover: 'one-last-kiss.png', buy: 6800, sell: 9800 },
  { title: 'Life Continues', cover: 'life-continues.png', buy: 9200, sell: 12800 },
];
export const controls = [
  { name: records[0].title + ' 张数', min: 1, max: 4, step: 1 },
  { name: records[1].title + ' 张数', min: 1, max: 4, step: 1 },
  { name: '整单优惠', min: 0, max: 3000, step: 500 },
  { name: '采购运费', min: 0, max: 2000, step: 200 },
  { name: '合寄运费', min: 0, max: 3000, step: 200 },
];
export const initial = () => ({ values: [2, 1, 1000, 800, 1200], stage: 0 });
export type Demo = ReturnType<typeof initial>;
export const money = (v: number) => '¥' + Math.floor(v / 100) + (v % 100 ? '.' + String(v % 100).padStart(2, '0') : '');
export const canChange = (d: Demo, i: number, dir: number) => {
  const c = controls[i], next = d.values[i] + dir * c.step;
  return d.stage < (i === 4 ? 3 : 1) && next >= c.min && next <= c.max;
};

// 采购与 web/src/core/batch-purchases.ts 一致。先分摊到每张，再按同款汇总。
export function receipt({ values, stage }: Demo) {
  const [a, b, coupon, freight, postage] = values;
  const count = a + b;
  const first = (v: number) => Math.floor(v / count) * a + Math.min(v % count, a);
  const cost = records[0].buy * a + records[1].buy * b + freight - coupon;
  const costA = records[0].buy * a + first(freight) - first(coupon);
  const grossA = records[0].sell * a, grossB = records[1].sell * b;
  const gross = grossA + grossB, deposit = 3000, due = grossA - deposit;
  // 两笔销售单按张数分配运费。最大余数法，余数相同则第一单先补分。
  const shipA = Math.floor((postage * a + Math.floor(count / 2)) / count);
  const net = gross - postage;
  const paid = stage >= 2, shipped = stage >= 3, done = stage === 4;
  return {
    count, cost, costA, shipA, gross, due, net, profit: net - cost,
    text: {
      ...Object.fromEntries(values.map((v, i) => ['v' + i, i < 2 ? String(v) : money(v)])),
      buy0: '实付 ' + money(costA), buy1: '实付 ' + money(cost - costA),
      buyHint: stage ? '已按张分摊。调整采购会重置交易进度。' : '调整张数，整单优惠和运费按张平摊。',
      saleHint: done ? `到手 ${money(net)} − 采购成本 ${money(cost)} = 利润 ${money(net - cost)}`
        : shipped ? `两单已合寄，运费按 ${count} 张分摊。等买家收货。`
        : paid ? '尾款已收齐。调好整包运费，两单一起寄。'
        : '同一位买家下了两单，第一单已付定金。',
      batch: stage ? '✓ 已入库' : '待入库', total: money(cost), count: '整单实付 · ' + count + ' 张',
      action: stage ? '重新调整采购' : '模拟入库 →',
      state: ['待收尾款', '待收尾款', '待发货', '已合寄', '已到账'][stage],
      sale0: money(grossA), sale1: money(grossB),
      info0: a + ' 张 · ' + (shipped ? '运费 ' + money(shipA) : paid ? '已收尾款' : '定金 ' + money(deposit)),
      info1: b + ' 张 · ' + (shipped ? '运费 ' + money(postage - shipA) : '已付全款'),
      balance: paid ? '成交合计' : '还需收取', amount: money(paid ? gross : due),
      result: done ? '到账 / 利润' : '预计到手 / 利润',
      income: money(net) + ' / ' + money(net - cost),
      trade: !paid ? '收尾款 ' + money(due) : !shipped ? '合并发货 · 2 单' : !done ? '确认收货' : '再试一次',
    } as Record<string, string>,
  };
}
