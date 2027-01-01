// 流转记录：一张副本从买入到售出、发货、退回的每一步，全部由现有单据推出，不另外录入。
// 单据上看不出的步骤（手动调库、移除、撤销过的退款和签收）由服务端随副本附上 moves（domain_copy_moves.py）。
// iOS 同口径见 ObiTrade/CopyHistory.swift，两端用 contracts/copy-history.json 核对。
import type {AlbumRecord, Sale, SaleItem, Shipment} from '../types';
import {costLabel, fmtJPY, shipFeeText, yuan, shipMethod, today} from './format';
import {paidOf} from './purchase';
import {stageOf} from './sale-progress';

export type StepKind = 'buy' | 'send' | 'arrive' | 'move' | 'trash' | 'sold' | 'ship' | 'received' | 'back' | 'refund' | 'wait';

export interface HistoryStep {
  kind: StepKind;
  title: string;
  /** YYYY-MM-DD；接下来的步骤和没填日期的买入为空 */
  date: string;
  details: string[];
  /** 详情页入口行上的短语 */
  brief: string;
  /** 点开看哪一批包裹、哪一笔交易 */
  shipmentId?: string;
  saleId?: string;
  /** 后来撤销了的步骤，默认收起 */
  undone?: true;
  /** 接下来要发生的 */
  next?: true;
  waitingSince?: string;
}

export interface HistoryGroup {
  key: string;
  title: string;
  note: string;
  /** 按发生先后 */
  steps: HistoryStep[];
}

export interface HistoryModules { acquisition: boolean; trading: boolean }

const some = (label: string, v?: string | null) => Number(v || 0) ? `${label} ${yuan(v)}` : '';
const step = (kind: StepKind, title: string, brief: string, date: string, details: string[] = [], more: Partial<HistoryStep> = {}): HistoryStep =>
  ({kind, title, brief, date: date.slice(0, 10), details: details.filter(Boolean), ...more});

const MOVES: Record<string, [StepKind, string, string]> = {
  overseas: ['move', '移到海外库存', '移到海外库存'], domestic: ['move', '移到国内库存', '移到国内库存'],
  trash: ['trash', '移入回收站', '移入回收站'], arrived: ['arrive', '到国内', '到国内'],
  returned: ['back', '买家退货', '买家退货'], refunded: ['refund', '退款', '已退款'],
};

function buyStep(r: AlbumRecord, acquisition: boolean): HistoryStep {
  if (!acquisition) return step('buy', '录入', '录入', r.createdAt || '');
  const paid = r.price === '' ? null : paidOf(r.price, r.buyPostage, r.coupon);
  return step('buy', '买入', '买入', r.date || '',
    [r.location || '', paid === null ? '' : r.currency === 'JPY' ? `${fmtJPY(paid)} 円` : yuan(paid)]);
}

function shipmentSteps(s: Shipment, id: string): HistoryStep[] {
  const at = s.items.findIndex(i => i.recordId === id), item = s.items[at];
  const link = {shipmentId: s.id, ...(s.status === 'cancelled' ? {undone: true as const} : {})};
  const fee = item.fee === null ? '' : `分摊 ${shipFeeText(s.currency, item.feeOriginal, item.fee)}`;
  const sent = step('send', '海外发出', '海外发出', s.date, [s.batch ? `批次 ${s.batch} 第 ${at + 1} 张` : '', shipMethod(s.method), fee], link);
  if (s.status === 'cancelled') return [sent];
  if (!s.arrivedDate) return [sent, step('wait', '等国内签收', '', '', [], {next: true, shipmentId: s.id, waitingSince: s.date})];
  const days = Math.round((Date.parse(s.arrivedDate) - Date.parse(s.date)) / 86400000);
  return [sent, step('arrive', '到国内', '到国内', s.arrivedDate, [days >= 0 ? `路上 ${days} 天` : ''], link)];
}

function saleSteps(s: Sale, item: SaleItem): HistoryStep[] {
  const sold = [s.channel, yuan(item.gross)], postage = some('寄出运费', item.postage);
  if (s.status === 'cancelled') return [step('sold', '售出', '售出', s.date, sold, {undone: true})];
  // 旧单没有发货日期，按售出时已经发出；没发货就退款的那次没有寄出
  const merged = !s.awaitingShip && !s.shippedDate && !s.unshipped;
  const steps = [merged ? step('sold', '售出并发出', '已发给买家', s.date, [...sold, postage], {saleId: s.id})
    : step('sold', '售出', '已售出', s.date, sold, {saleId: s.id})];
  if (s.shippedDate && !s.unshipped) steps.push(step('ship', s.shipGroup ? '合并发给买家' : '发给买家', '已发给买家', s.shippedDate, [postage]));
  if (s.receivedDate) steps.push(step('received', '确认收货', '买家已收货', s.receivedDate));
  const refund = `退款 ${yuan(item.refund || 0)}`, on = s.refundDate || s.date;
  if (s.status === 'returned') steps.push(step('back', '买家退货，回到库存', '买家退货', on, [refund, some('寄回运费', item.returnPostage)]));
  if (s.status === 'refunded') steps.push(s.unshipped ? step('refund', '没发货就退款，专辑没有寄出', '已退款', on, [refund])
    : step('refund', '退款，专辑留给买家', '已退款', on, [refund]));
  if (s.status === 'shipping') {
    const stage = stageOf(s);
    const start = stage === 'sent' ? s.shippedDate : stage === 'ship' ? s.balancePaid : '';
    steps.push(step('wait', stage === 'balance' ? '等买家付尾款' : stage === 'ship' ? '等着发货' : '等买家确认收货', '', '', [], {next: true, waitingSince: start || s.date}));
  }
  return steps;
}

function saleNote(s: Sale, item: SaleItem): string {
  if (s.unshipped) return '已退款';
  if (s.status === 'returned') return Number(item.net) < 0 ? `损失 ${yuan(-Number(item.net))}` : '';
  return `${s.status === 'shipping' ? '预计到手' : '到手'} ${yuan(item.net)}`;
}

const itemOf = (xs: {recordId: string}[], id: string) => xs.some(i => i.recordId === id);
const order = (a: HistoryStep, b: HistoryStep) => a.next ? 1 : b.next ? -1 : a.date.localeCompare(b.date);

/** 按发生先后的分组：入手在前，之后每次售出一组。一次售出退回之后再调库、再运输，仍算在那一组里 */
export function copyHistory(r: AlbumRecord, sales: Sale[], shipments: Shipment[], modules: HistoryModules): HistoryGroup[] {
  const cost = costLabel(r);
  const first: HistoryGroup = {key: 'start', title: '入手', note: modules.acquisition ? cost : '', steps: [buyStep(r, modules.acquisition)]};
  const mine = modules.trading ? sales.filter(s => itemOf(s.items, r.id)) : [];
  const live = mine.filter(s => s.status !== 'cancelled').sort((a, b) => a.date.localeCompare(b.date) || a.createdAt.localeCompare(b.createdAt));
  const groups = live.map((s, n): HistoryGroup => {
    const item = s.items.find(i => i.recordId === r.id)!;
    return {key: s.id, title: `第 ${n + 1} 次售出`, note: saleNote(s, item), steps: saleSteps(s, item)};
  });
  // 专辑回到手里之后的步骤，归到最近一次退回的那组
  const home = (date: string) => {
    let group = first;
    live.forEach((s, n) => { if ((s.status === 'returned' || s.unshipped) && s.refundDate && s.refundDate <= date) group = groups[n]; });
    return group;
  };
  for (const s of shipments.filter(x => itemOf(x.items, r.id))) home(s.date).steps.push(...shipmentSteps(s, r.id));
  for (const s of mine.filter(x => x.status === 'cancelled')) home(s.date).steps.push(...saleSteps(s, s.items.find(i => i.recordId === r.id)!));
  for (const m of r.moves ?? []) {
    const known = MOVES[m.kind];
    if (!known || (!modules.trading && (m.kind === 'returned' || m.kind === 'refunded'))) continue;
    const group = groups.find(g => g.key === m.of) ?? home(m.at.slice(0, 10));
    group.steps.push(step(known[0], known[1], known[2], m.at, [], m.undone ? {undone: true} : {}));
  }
  // 买入固定在最前：补填的买入日期可能晚于其他步骤，没填的也不该跑到后面
  const [buy, ...rest] = first.steps;
  first.steps = [buy, ...rest.sort(order)];
  groups.forEach(g => g.steps.sort(order));
  return [first, ...groups];
}

/** 现在停在哪一步：最后一组里最后一个没撤销、已经发生的 */
export function currentStep(groups: HistoryGroup[]): HistoryStep | undefined {
  for (const g of [...groups].reverse()) {
    const hit = [...g.steps].reverse().find(s => !s.next && !s.undone);
    if (hit) return hit;
  }
  return undefined;
}

export interface HistoryInterval {days: number; length: number; label: string; transit: boolean}

/** 按自然日跨组计算；撤销和预告不打断有效时间轴。整页共用一个比例尺。 */
export function historyIntervals(groups: HistoryGroup[], asOf = today()) {
  const result = new Map<HistoryStep, HistoryInterval>();
  let previous: HistoryStep | undefined, longest = 0;
  for (const group of groups) for (const s of group.steps) {
    if (s.undone) continue;
    if (s.next) {
      const days = day(asOf) - day(s.waitingSince ?? '');
      if (!Number.isFinite(days) || days < 0) continue;
      result.set(s, {days, length: 0, label: days === 0 ? '今天开始' : `已等 ${days} 天`, transit: false});
      longest = Math.max(longest, days);
      continue;
    }
    const from = previous;
    previous = s;
    if (!from) continue;
    const days = day(s.date) - day(from.date);
    if (!Number.isFinite(days) || days < 0) continue;
    const transit = from.kind === 'send' && s.kind === 'arrive' && !!s.shipmentId && s.shipmentId === from.shipmentId;
    const prefix = transit ? '路上' : from.title.length <= 7 ? from.title + '后' : '相隔';
    result.set(s, {days, length: 0, label: days ? prefix + ' ' + days + ' 天' : from.title + '当天', transit});
    longest = Math.max(longest, days);
  }
  const scale = Math.min(10, 112 / Math.max(1, longest));
  for (const gap of result.values()) gap.length = gap.days * scale;
  return result;
}

function day(date: string) {
  const ms = Date.parse(date);
  return Number.isFinite(ms) && new Date(ms).toISOString().slice(0, 10) === date ? ms / 86400000 : NaN;
}

/** 从原始买入日计到当前有效售出日，退回在库的副本计到今天。 */
export function holdingDuration(record: Pick<AlbumRecord, 'date' | 'status'>, groups: HistoryGroup[], asOf: string) {
  if (!record.date || record.status === 'trash') return null;
  const sold = record.status === 'shipping' || record.status === 'sold';
  const sale = sold ? groups.at(-1)?.steps.find(s => s.kind === 'sold' && !s.undone)?.date : undefined;
  if (sold && !sale) return null;
  const end = day(sale ?? asOf), days = end - day(record.date);
  if (!Number.isFinite(days) || days < 0 || !(end <= day(asOf))) return null;
  return {purchase: record.date, sale, days};
}
