// 官网虚构交易，所有计算以人民币分为单位。独立试算整批卖出，委托只交付各一张。
export const records = [
  { title: 'One Last Kiss', cover: 'one-last-kiss.png', buy: 6800, sell: 9800 },
  { title: 'Life Continues', cover: 'life-continues.png', buy: 9200, sell: 12800 },
];
export const controls = [
  { name: '第一款张数', min: 1, max: 4, step: 1 },
  { name: '第二款张数', min: 1, max: 4, step: 1 },
  { name: '整单优惠', min: 0, max: 3000, step: 500 },
  { name: '采购运费', min: 0, max: 2000, step: 200 },
  { name: '合寄运费', min: 0, max: 3000, step: 200 },
  { name: '约定价', min: 8000, max: 18000, step: 500 },
  { name: '定金', min: 0, max: 18000, step: 1000 },
];
export const initial = () => ({ values: [2, 1, 1000, 800, 1200, 10000, 3000], stage: 0 });
export const emptyScan = () => ({ disc: 0, scanned: false, version: -1, obi: -1, verified: false });
export type Order = { scan: ReturnType<typeof emptyScan>; customer: string; title: string; cover: string; offer: number; found: boolean };
export type Demo = ReturnType<typeof initial> & { order?: Order };
export function example(customer: string, title: string, cover: string): Demo {
  return { ...initial(), order: {scan: emptyScan(), customer, title, cover, offer: 0, found: false} };
}
export const money = (v: number): string => v < 0 ? '−' + money(-v)
  : '¥' + Math.floor(v / 100) + (v % 100 ? '.' + String(v % 100).padStart(2, '0') : '');
export const canChange = (d: Demo, i: number, dir: number) => {
  const c = controls[i], next = d.values[i] + dir * c.step;
  if (i === 5 && next < d.values[6] || i === 6 && next > d.values[5]) return false;
  return d.stage < (i === 4 ? 3 : 1) && next >= c.min && next <= c.max;
};

export const offers = [6800, 7800];
// 采购按录入顺序分配每项费用的余分。每款首张交付，其余成本保留在库存。
export function receipt({ values, stage, order }: Demo) {
  const [a, b, coupon, freight, postage, price, held] = values;
  const count = a + b;
  const first = (v: number) => Math.floor(v / count) * a + Math.min(v % count, a);
  const share = (v: number, i: number) => Math.floor(v / count) + (i < v % count ? 1 : 0);
  const buy = order ? offers[order.offer] : records[0].buy;
  const cost = buy * a + records[1].buy * b + freight - coupon;
  const costA = buy * a + first(freight) - first(coupon);
  const soldCost = order ? buy + records[1].buy + share(freight,0) + share(freight,a)
    - share(coupon,0) - share(coupon,a) : cost;
  const unitsA = order ? 1 : a, unitsB = order ? 1 : b, sold = unitsA + unitsB;
  const grossA = order ? price : records[0].sell * a, grossB = records[1].sell * unitsB;
  const gross = grossA + grossB, deposit = order ? held : 3000, due = grossA - deposit;
  const shipA = Math.floor((postage * unitsA + Math.floor(sold / 2)) / sold);
  const net = gross - postage, profit = net - soldCost;
  const paid = stage >= 2 || !due, shipped = stage >= 3, done = stage === 4;
  const customer = order?.customer ?? '';
  const title = order?.title ?? records[0].title;
  const rate = Math.round(profit * 100 / gross);
  const verified = order?.scan.verified;
  const edition = verified ? catalog(order, order.scan.version) + ' ' + sides[order.scan.obi] : '';
  const name = order ? customer + '的两单' : '两单';
  const saleHint = done ? `到手 ${money(net)} − 已售成本 ${money(soldCost)} = ${money(profit)}`
    : shipped ? `${name}已合寄，运费按 ${sold} 张分摊。`
    : paid ? '货款已收齐。调好整包运费，两单一起寄。'
    : order ? `${customer}的第二单已付清，第一单抵扣定金 ${money(deposit)}。`
    : '同一位买家下了两单，第一单已付定金。';
  return {
    count, cost, costA, soldCost, shipA, gross, due, net, profit,
    text: {
      ...Object.fromEntries(values.map((v, i) => ['v' + i, i < 2 ? String(v) : money(v)])),
      searchHint: stage ? `${customer}的委托已交付，重开委托可更换专辑。` : `帮${customer}找盘，不限版本。试试搜「陈奕迅」。`,
      edit: stage ? '重开委托' : '重新找盘',
      title, customer, unit: money(buy) + ' / 张',
      edition, purchase: order && !verified ? '先扫码核版 →' : stage ? '重新调整采购' : order ? '模拟入库并交付 →' : '模拟入库 →',
      buy0: '实付 ' + money(costA), buy1: '实付 ' + money(cost - costA),
      buyHint: order ? `${customer}每款要 1 张。交付 2 张，另留库存 ${count - sold} 张。`
        : stage ? '已按张分摊。调整采购会重置交易进度。' : '调整张数，整单优惠和运费按张平摊。',
      saleHint: order && !stage ? '模拟入库后，按约定价交付两张，再收尾款。' : saleHint,
      batch: stage ? '✓ 已入库' : '待入库', total: money(cost), count: '整单实付 ' + count + ' 张',
      state: order && !stage ? '待入库' : done ? '已到账' : shipped ? '已合寄' : paid ? '待发货' : '待收尾款',
      sale0: money(grossA), sale1: money(grossB),
      info0: unitsA + ' 张  ' + (shipped ? '运费 ' + money(shipA) : paid ? '已付全款' : '定金 ' + money(deposit)),
      info1: unitsB + ' 张  ' + (shipped ? '运费 ' + money(postage - shipA) : '已付全款'),
      balance: paid ? '成交合计' : '还需收取', amount: money(paid ? gross : due),
      result: done ? '到账 / 利润' : '预计到手 / 利润',
      income: money(net) + ' / ' + money(profit),
      trade: order && !stage ? '请先模拟入库' : !paid ? '收尾款 ' + money(due) : !shipped ? '合并发货 · 2 单' : !done ? '确认收货' : order ? '再帮这位客户找盘' : '再试一次',
      status: stage ? '已交付' : order?.found ? '已找到' : '待找',
      remainder: stage >= 2 ? '已收齐' : '尾款 ' + money(due),
      estimate: stage ? `两单毛利 ${money(profit)}  ${rate}%` : '各 1 张，入库后计算毛利',
      next: stage ? '查看交易 →' : order?.scan.verified ? '两张一起采购 →' : '去唱片店查重 →',
      pick: stage ? '查看委托 →' : order?.found ? '已找到，查看委托 →' : '标记已找到 →',
    } as Record<string, string>,
  };
}

// 虚构的同码发行版。条码仅作本店示例，核版不从标题或侧标推断。
export const sides = ['带侧标','无侧标','原无侧标'];
export function catalog(o: Order, version: number) {
  return 'OBI-' + String(sampleId(o.cover) * 10 + version + 1).padStart(4,'0');
}
export function sampleId(file: string) {
  return Array.from(file).reduce((hash,c) => (hash * 31 + c.charCodeAt(0)) % 997, 1);
}
export function checkEdition(o: Order) {
  const s = o.scan;
  if (s.disc !== 0 || !s.scanned) return '先扫委托盘，再核对发行版。';
  if (s.version < 0) return '请选择与盒脊编号一致的发行版。';
  if (s.version !== sampleId(o.cover) % 2) return '编号不符，请再看一下盒脊。';
  if (s.obi < 0) return '编号相符，再核对这张实物的侧标。';
  if (s.obi !== (o.offer ? 0 : 1)) return '侧标与示例实物不符，请重新核对。';
  return '';
}
