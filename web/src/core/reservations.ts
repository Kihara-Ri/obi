// 预定单（服务端 domain_reservations.py）：随 state.settings['reservations-v1'] 下发，写入走 /api/reservations。
// 条目没有价格：待找 wanted → 已找到 found（关联库存副本）→ 已交付 delivered（记在销售单上）。
import {api} from './api';

export type ReserveStatus = 'wanted' | 'found' | 'delivered';
export interface ReserveItem {
  id: string; artist: string; title: string; requirement: string; note: string;
  status: ReserveStatus; recordId?: string; saleId?: string;
}
export interface ReservePerson {
  id: string; name: string; due: string; deposit: string; note: string; createdAt: string;
  depositSaleId?: string; items: ReserveItem[];
}
export interface Reservations {revision: number; people: ReservePerson[]}
/** 交付（记录售出）时带进售出表单的预定人；deposit 只在第一次交付时非 0 */
export interface Delivery {personId: string; name: string; deposit: string}

export function reservationsOf(settings: Record<string, unknown>): Reservations {
  const raw = settings['reservations-v1'] as Partial<Reservations> | undefined;
  if (!raw || !Number.isInteger(raw.revision) || !Array.isArray(raw.people)) return {revision: 0, people: []};
  return {revision: raw.revision!, people: raw.people};
}

/** 已找到、尚未交付的副本 → 预定人称呼：带「已预定」标签，不能上架 */
export function reservedBy(doc: Reservations): Map<string, string> {
  return new Map(doc.people.flatMap(p => p.items.filter(i => i.status === 'found' && i.recordId)
    .map(i => [i.recordId!, p.name] as const)));
}

const norm = (s: string) => s.normalize('NFKC').toLocaleLowerCase().replace(/[\s'’"“”·・.,，。!！?？:：\-–—_()（）[\]【】]/g, '');

/** 新增专辑时找待找条目：专辑名一致，且艺人一致（条目没写艺人时只比专辑名） */
export function matchWanted(doc: Reservations, title: string, artist: string): {person: ReservePerson; item: ReserveItem} | null {
  const t = norm(title), a = norm(artist);
  if (!t) return null;
  for (const person of doc.people) for (const item of person.items) {
    if (item.status === 'wanted' && norm(item.title) === t && (!item.artist || norm(item.artist) === a)) return {person, item};
  }
  return null;
}

export function deliveryOf(person: ReservePerson): Delivery {
  return {personId: person.id, name: person.name, deposit: person.depositSaleId ? '0.00' : person.deposit};
}

export const itemLabel = (i: Pick<ReserveItem, 'title' | 'artist'>) => [i.title, i.artist].filter(Boolean).join(' — ');

export function reserveAct(revision: number, action: string, payload: Record<string, unknown>) {
  return api<Reservations>('reservations', {action, expectedRevision: revision, ...payload});
}
