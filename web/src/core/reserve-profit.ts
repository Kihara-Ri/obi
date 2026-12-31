// 委托的价格与毛利（只用于显示）。价格留空 = 按全款，价格就是定金（2026-12-31 用户定案）。
// 毛利 = 价格 − 买入成本 − 寄出运费 − 包装费（交付前两项是预估）；利润率 = 毛利 ÷ 价格。
// 交付后改用销售单上的实际数。成本缺失就没有毛利，永不当 0。
import type {AlbumRecord, Sale} from '../types';
import type {ReserveItem, ReservePerson} from './reservations';

export function itemPrice(i: Pick<ReserveItem, 'price' | 'deposit'>): number | null {
  if (i.price !== undefined) return Number(i.price);
  return Number(i.deposit) > 0 ? Number(i.deposit) : null;
}

const round = (n: number) => Math.round(n * 100) / 100;

export interface Profit {price: number; profit: number; rate: number | null}

/** 这张的毛利；价格或成本还不知道时为 null */
export function itemProfit(i: ReserveItem, rec: AlbumRecord | undefined, sales: Sale[]): Profit | null {
  if (i.status === 'delivered') {
    const sold = sales.find(s => s.id === i.saleId)?.items.find(x => x.recordId === i.recordId);
    if (!sold || sold.profit === null) return null;
    const price = Number(sold.gross), profit = Number(sold.profit);
    return {price, profit, rate: price > 0 ? profit / price : null};
  }
  const price = itemPrice(i);
  if (price === null || !rec || rec.cost === null) return null;
  const profit = round(price - Number(rec.cost) - Number(i.postage ?? 0) - Number(i.packing ?? 0));
  return {price, profit, rate: price > 0 ? profit / price : null};
}

export const percent = (rate: number | null) => rate === null ? '' : `${Math.round(rate * 100)}%`;

export interface ReserveTotals {
  /** 还没交付的张数 */ open: number;
  receivable: number; deposit: number; balance: number;
  /** 价格和成本都知道的那几张 */ profit: number; profitPrice: number; counted: number;
  unpriced: number; unknownCost: number;
}

/** 还没交付的部分：应收、已收定金（含没抵扣的旧版整次定金）、尾款、预计毛利 */
export function reserveTotals(people: ReservePerson[], rec: (id: string) => AlbumRecord | undefined): ReserveTotals {
  const t: ReserveTotals = {open: 0, receivable: 0, deposit: 0, balance: 0, profit: 0, profitPrice: 0, counted: 0, unpriced: 0, unknownCost: 0};
  for (const order of people.flatMap(p => p.orders)) {
    const items = order.items.filter(i => i.status !== 'delivered');
    const legacy = order.depositSaleId ? 0 : Number(order.deposit) || 0;
    let paid = legacy;
    t.deposit += legacy;
    for (const i of items) {
      t.open++;
      t.deposit += Number(i.deposit ?? 0);
      const price = itemPrice(i);
      if (price === null) { t.unpriced++; continue; }
      t.receivable += price;
      paid += Number(i.deposit ?? 0);
      const linked = i.recordId ? rec(i.recordId) : undefined;
      const profit = itemProfit(i, linked, []);
      if (!profit) { t.unknownCost++; continue; }
      t.profit += profit.profit; t.profitPrice += profit.price; t.counted++;
    }
    t.balance += Math.max(0, items.reduce((n, i) => n + (itemPrice(i) ?? 0), 0) - paid);
  }
  return {...t, receivable: round(t.receivable), deposit: round(t.deposit), balance: round(t.balance), profit: round(t.profit)};
}

/** 摘要格子里的金额：整数不带 .00，三格才放得下手机 */
export const yuanShort = (n: number) => `${n < 0 ? '−' : ''}¥${Math.abs(n).toLocaleString('zh-CN', {maximumFractionDigits: 2})}`;
