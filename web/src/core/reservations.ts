// 预定（服务端 domain_reservations.py）：自己想要的专辑（mine）+ 客户 › 委托 › 专辑。随 state.settings['reservations-v1'] 下发，
// 写入走 /api/reservations。客户长期保留；每次委托有自己的约定日期和定金，第一次交付时抵扣。
// 条目没有价格：待找 wanted → 已找到 found（关联库存副本）→ 已交付 delivered（记在销售单上）。
// 自己想要的只有 wanted → found（已入手）；条目操作用 personId / orderId = ME，不挡上架、不交付。
import {api} from './api';

export type ReserveStatus = 'wanted' | 'found' | 'delivered';
export interface ReserveItem {
  id: string; artist: string; title: string; requirement: string; note: string;
  status: ReserveStatus; recordId?: string; saleId?: string;
  /** 从专辑搜索里选的：MusicBrainz release group / Discogs master；手动填写的没有 */
  albumId?: string; source?: 'musicbrainz' | 'discogs'; year?: string; cover?: string;
}
/** 专辑搜索里选中的一张（只确认专辑，不确认版本；版本等买到后扫条码定） */
export type PickedAlbum = Required<Pick<ReserveItem, 'title' | 'artist' | 'albumId' | 'source'>> & Pick<ReserveItem, 'year' | 'cover'>;
export interface ReserveOrder {
  id: string; createdAt: string; due: string; deposit: string; note: string;
  depositSaleId?: string; items: ReserveItem[];
}
export interface ReservePerson {id: string; name: string; note: string; createdAt: string; orders: ReserveOrder[]}
export interface Reservations {revision: number; mine: ReserveItem[]; people: ReservePerson[]}
export const ME = 'me';
/** 交付（记录售出）时带进售出表单的客户；deposit = 本次涉及、还没抵扣过的委托定金合计 */
export interface Delivery {personId: string; name: string; deposit: string}

export function reservationsOf(settings: Record<string, unknown>): Reservations {
  const raw = settings['reservations-v1'] as Partial<Reservations> | undefined;
  if (!raw || !Number.isInteger(raw.revision) || !Array.isArray(raw.people)) return {revision: 0, mine: [], people: []};
  return {revision: raw.revision!, mine: Array.isArray(raw.mine) ? raw.mine : [], people: raw.people.map(p => ({...p, orders: Array.isArray(p.orders) ? p.orders : []}))};
}

export const itemsOf = (p: ReservePerson) => p.orders.flatMap(o => o.items);
/** 自己想要的清单包成「一位客户、一次委托」：条目表单、添加专辑表单与客户共用（服务端 mine_owner 同口径） */
export const mineOwner = (doc: Reservations): {person: ReservePerson; order: ReserveOrder} => {
  const order: ReserveOrder = {id: ME, createdAt: '', due: '', deposit: '0', note: '', items: doc.mine};
  return {person: {id: ME, name: '我', note: '', createdAt: '', orders: [order]}, order};
};
/** 委托还没交付完（或还没有专辑）：显示在客户卡片上；交付完的折叠进历史 */
export const orderOpen = (o: ReserveOrder) => !o.items.length || o.items.some(i => i.status !== 'delivered');

/** 已找到、尚未交付的副本 → 客户称呼：带「已预定」标签，不能上架 */
export function reservedBy(doc: Reservations): Map<string, string> {
  return new Map(doc.people.flatMap(p => itemsOf(p).filter(i => i.status === 'found' && i.recordId)
    .map(i => [i.recordId!, p.name] as const)));
}

const norm = (s: string) => s.normalize('NFKC').toLocaleLowerCase().replace(/[\s'’"“”·・.,，。!！?？:：\-–—_()（）[\]【】]/g, '');

/** 新增专辑时找待找条目：专辑名一致，且艺人一致（条目没写艺人时只比专辑名）。客户的委托优先，其次自己想要的 */
export function matchWanted(doc: Reservations, title: string, artist: string): {personId: string; name: string; item: ReserveItem} | null {
  const t = norm(title), a = norm(artist);
  if (!t) return null;
  const hit = (item: ReserveItem) => item.status === 'wanted' && norm(item.title) === t && (!item.artist || norm(item.artist) === a);
  for (const person of doc.people) for (const item of itemsOf(person)) if (hit(item)) return {personId: person.id, name: person.name, item};
  const mine = doc.mine.find(hit);
  return mine ? {personId: ME, name: '我', item: mine} : null;
}

/** 交付这些副本时抵扣的定金：涉及的委托里还没抵扣过的定金合计（服务端 deliver 同口径） */
export function deliveryOf(person: ReservePerson, recordIds: string[]): Delivery {
  const ids = new Set(recordIds);
  const deposit = person.orders.filter(o => !o.depositSaleId && o.items.some(i => i.status === 'found' && ids.has(i.recordId!)))
    .reduce((sum, o) => sum + Number(o.deposit), 0);
  return {personId: person.id, name: person.name, deposit: deposit.toFixed(2)};
}

export const itemLabel = (i: Pick<ReserveItem, 'title' | 'artist'>) => [i.title, i.artist].filter(Boolean).join(' — ');
export const shortDate = (d: string) => d ? d.slice(5, 10).replace('-', '/') : '';

export function reserveAct(revision: number, action: string, payload: Record<string, unknown>) {
  return api<Reservations>('reservations', {action, expectedRevision: revision, ...payload});
}
