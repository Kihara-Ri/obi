// 导出清单的内容（不含画法，画法在 list-canvas）：库存清单按国内现货 / 在途 / 海外分段，让别人知道哪些能立即发货；
// 委托清单按一位客户列出还没交付的专辑与价格、定金、还需支付。两种成本（2026-12-08 用户定案）：自己的采购运输成本（cost）
// 只给自己看；对外成本 = 成本 + 人工费（成本 × 比例 + 固定费），进到整元，清单上「显示成本」显示的是它。
// 售价 = 对外成本 + 利润，进到整元；个别专辑可手动定价（record.askPrice），覆盖自动算的。
// 成本待补的写「待定」，不算进合计（红线 3：成本缺失不当 0）。这里的数只用于显示，不回写账本。
import type {AlbumRecord} from '../types';
import {labelTags} from '../types';
import {bareName, deliveryOf, orderOpen, reservedBy, type ReserveItem, type Reservations, type ReservePerson} from './reservations';

export type Tone = 'ready' | 'wait' | 'far';
export interface ListRow {key: string; cover: string; title: string; artist: string; meta: string; price: number | null; cost: number | null; note: string;
  /** 实物照片地址（只有库存清单且选了「附实物照片」时有） */
  photos?: string[]}
/** 一张专辑的定价：own 自己的成本，shown 对外成本，auto 自动算的售价，price 最终售价（手动定的优先） */
export interface Pricing {own: number | null; shown: number | null; auto: number | null; price: number | null; custom: boolean}
export interface ListSection {title: string; hint: string; tone: Tone; rows: ListRow[]}
export interface ListTotal {label: string; value: string; strong?: boolean}
export interface ListDoc {title: string; subtitle: string; sections: ListSection[]; totals: ListTotal[]; showPrice: boolean; showCost: boolean}
export interface ListOptions {profit: number; laborRate: number; laborFee: number; showPrice: boolean; showCost: boolean; date: string;
  photos?: boolean}

/** 进到整元；先按分取整，免得 183.2 + 50 这类浮点尾数多进一元 */
const up = (v: number) => Math.ceil(Math.round(v * 100) / 100);
const amount = (v: string | null | undefined) => v === null || v === undefined || v === '' || !Number.isFinite(Number(v)) ? null : Number(v);

/** 对外成本 = 成本 + 成本 × 人工费比例（%）+ 固定人工费，进到整元；成本缺失返回 null */
export function shownCost(cost: string | null | undefined, opt: Pick<ListOptions, 'laborRate' | 'laborFee'>): number | null {
  const own = amount(cost);
  return own === null ? null : up(own * (1 + opt.laborRate / 100) + opt.laborFee);
}

/** 一张专辑的定价：售价 = 对外成本 + 利润，进到整元；有手动定价就用手动的 */
export function pricing(r: Pick<AlbumRecord, 'cost' | 'askPrice'>, opt: Pick<ListOptions, 'profit' | 'laborRate' | 'laborFee'>): Pricing {
  const shown = shownCost(r.cost, opt), auto = shown === null ? null : up(shown + opt.profit), ask = amount(r.askPrice);
  return {own: amount(r.cost), shown, auto, price: ask ?? auto, custom: ask !== null};
}

/** 还在找的条目没有库存封面：用选专辑时存下的封面，没有就退回 Cover Art Archive（同 ReserveCover） */
const caa = (i: {albumId?: string; source?: string}) =>
  i.source === 'musicbrainz' && i.albumId ? `https://coverartarchive.org/release-group/${i.albumId}/front-250` : '';
const money = (v: number) => `¥${Number(v.toFixed(2)).toLocaleString('zh-CN')}`;
const order = (a: {artist: string; title: string}, b: {artist: string; title: string}) =>
  bareName(a.artist).localeCompare(bareName(b.artist), 'zh-CN') || bareName(a.title).localeCompare(bareName(b.title), 'zh-CN');
/** 给别人看的版本标签：去掉「包装待核对」这类只对自己有意义的状态 */
const metaOf = (r: AlbumRecord) => labelTags(r).filter(t => !t.includes('待核对')).join(' · ');

function rowOf(r: AlbumRecord, opt: ListOptions, note = ''): ListRow {
  const p = pricing(r, opt);
  return {key: r.id, cover: r.cover, title: r.title, artist: r.artist, meta: metaOf(r), note, price: p.price, cost: p.shown};
}

/** 一张专辑的实物照片地址（带照片版本，与详情页同一地址，可走缓存） */
export const photosOf = (r: Pick<AlbumRecord, 'id' | 'photoCount' | 'photoRevision'>) =>
  Array.from({length: r.photoCount || 0}, (_, i) => `/api/photo/${r.id}/${i}?photoRevision=${r.photoRevision ?? 0}`);

/** 清单里有价格可调的那些副本（库存清单的全部、委托清单里已找到的），给导出表单逐张调价用 */
export function pricedRecords(records: AlbumRecord[], doc: Reservations, person?: ReservePerson): AlbumRecord[] {
  if (!person) {
    const held = reservedBy(doc);
    return STOCK.flatMap(s => records.filter(r => r.status === s.status && !held.has(r.id)).sort(order));
  }
  const ids = new Set(person.orders.filter(orderOpen).flatMap(o => o.items)
    .filter(i => i.status === 'found' && i.recordId).map(i => i.recordId!));
  return records.filter(r => ids.has(r.id)).sort(order);
}

const STOCK: {status: AlbumRecord['status']; title: string; hint: string; tone: Tone}[] = [
  {status: 'domestic', title: '国内现货', hint: '可以立即发货', tone: 'ready'},
  {status: 'transit', title: '在途', hint: '正在运回国内，到了就能发', tone: 'wait'},
  {status: 'overseas', title: '海外', hint: '还在海外，要等下一批集运', tone: 'far'},
];

/** 库存清单：在库（国内 / 在途 / 海外）的副本，已被委托预定的不列（给不了别人） */
export function stockList(records: AlbumRecord[], doc: Reservations, opt: ListOptions): ListDoc {
  const held = reservedBy(doc);
  const sections = STOCK.map(s => ({title: s.title, hint: s.hint, tone: s.tone,
    rows: records.filter(r => r.status === s.status && !held.has(r.id)).sort(order)
      .map(r => opt.photos ? {...rowOf(r, opt), photos: photosOf(r)} : rowOf(r, opt))}))
    .filter(s => s.rows.length);
  const count = sections.reduce((n, s) => n + s.rows.length, 0);
  return {title: '专辑清单', subtitle: `${opt.date} · 共 ${count} 张`, sections, totals: [], showPrice: opt.showPrice, showCost: opt.showCost};
}

/** 委托清单：一位客户还没交付的专辑。到货的可交付、买到还在路上的、还在找的分三段；
 *  合计只算有价格的（找到且成本已知），还需支付 = 合计 − 这些专辑的定金（含旧版整次定金，与交付时抵扣同口径） */
export function orderList(person: ReservePerson, rec: (id: string) => AlbumRecord | undefined, opt: ListOptions): ListDoc {
  const open = person.orders.filter(orderOpen).flatMap(o => o.items).filter(i => i.status !== 'delivered');
  const deposit = (d?: string) => d !== undefined && Number(d) > 0 ? `定金 ${money(Number(d))}` : '';
  const found = open.filter(i => i.status === 'found' && i.recordId && rec(i.recordId));
  const ready = found.filter(i => rec(i.recordId!)!.status === 'domestic');
  const coming = found.filter(i => rec(i.recordId!)!.status !== 'domestic');
  const bought = open.filter(i => i.status === 'found' && !i.recordId);   // 记了找到、还没入库：列在已买到，价格待定
  const wanted = open.filter(i => !found.includes(i) && !bought.includes(i));
  const itemRow = (i: ReserveItem) => ({key: i.id, cover: i.cover || caa(i), title: i.title,
    artist: i.artist, meta: i.requirement, price: null, cost: null, note: deposit(i.deposit)});
  const foundRows = (items: typeof found) => items.map(i => rowOf(rec(i.recordId!)!, opt, deposit(i.deposit))).sort(order);
  const sections: ListSection[] = [
    {title: '已到货', hint: '可以交付', tone: 'ready' as Tone, rows: foundRows(ready)},
    {title: '已买到', hint: '正在运回，到了就交付', tone: 'wait' as Tone, rows: [...foundRows(coming), ...bought.map(itemRow).sort(order)]},
    {title: '还在找', hint: '找到后再定价格', tone: 'far' as Tone, rows: wanted.map(itemRow).sort(order)},
  ].filter(s => s.rows.length);
  const priced = sections.slice(0, 2).flatMap(s => s.rows).filter(r => r.price !== null);
  const sum = priced.reduce((n, r) => n + r.price!, 0);
  const pricedIds = found.filter(i => pricing(rec(i.recordId!)!, opt).price !== null).map(i => i.recordId!);
  const paid = Number(deliveryOf(person, pricedIds).deposit);
  const unpriced = found.length - priced.length;
  const totals: ListTotal[] = priced.length && opt.showPrice ? [
    {label: `合计 ${priced.length} 张`, value: money(sum)},
    ...(paid ? [{label: '已付定金', value: `−${money(paid)}`}] : []),
    {label: '还需支付', value: money(Math.max(0, sum - paid)), strong: true},
  ] : [];
  if (unpriced && opt.showPrice) totals.push({label: `另有 ${unpriced} 张价格待定`, value: ''});
  const count = open.length;
  return {title: `${person.name} · 委托清单`, subtitle: `${opt.date} · 共 ${count} 张`, sections, totals, showPrice: opt.showPrice, showCost: opt.showCost};
}
