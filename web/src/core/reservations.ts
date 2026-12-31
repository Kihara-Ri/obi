// 预定（服务端 domain_reservations.py）：自己想要的专辑（mine）+ 客户 › 委托 › 专辑。随 state.settings['reservations-v1'] 下发，
// 写入走 /api/reservations。客户长期保留；每次委托有自己的约定日期，定金按张记（价格没定的先空着），
// 这张交付时抵扣；委托上的 deposit 是旧版整次定金，仍计入合计，第一次交付时抵扣。
// 价格与利润见 core/reserve-profit。待找 wanted → 已找到 found（关联库存副本）→ 已交付 delivered（记在销售单上）。
// 自己想要的只有 wanted → found（已入手）；条目操作用 personId / orderId = ME，不挡上架、不交付。
import {api} from './api';
import type {AlbumRecord} from '../types';

export type ReserveStatus = 'wanted' | 'found' | 'delivered';
export interface ReserveItem {
  id: string; artist: string; title: string; requirement: string; note: string;
  status: ReserveStatus; recordId?: string; saleId?: string;
  /** 经 MCP 加入时的调用方，如「MCP · ChatGPT」 */
  via?: string;
  /** 待找时：上次取消关联的那张副本（再点「找到了」时排第一） */
  lastRecordId?: string;
  /** 这张收的定金；没有 = 还没定 */
  deposit?: string;
  /** 价格：只有定金占一部分时才填，留空按全款（core/reserve-profit 的 itemPrice） */
  price?: string;
  /** 寄出运费、包装费的预估，只用来算预计毛利 */
  postage?: string; packing?: string;
  /** 从专辑搜索里选的：MusicBrainz release group / Discogs master；手动填写的没有 */
  albumId?: string; source?: 'musicbrainz' | 'discogs'; year?: string; cover?: string;
}
/** 专辑搜索里选中的一张（只确认专辑，不确认版本；版本等买到后扫条码定） */
export type PickedAlbum = Required<Pick<ReserveItem, 'title' | 'artist' | 'albumId' | 'source'>> & Pick<ReserveItem, 'year' | 'cover' | 'deposit'>;
export interface ReserveOrder {
  id: string; createdAt: string; due: string; deposit: string; note: string;
  depositSaleId?: string; items: ReserveItem[];
}
export interface ReservePerson {id: string; name: string; note: string; createdAt: string; orders: ReserveOrder[]}
export interface Reservations {revision: number; mine: ReserveItem[]; people: ReservePerson[]}
export const ME = 'me';
/** 交付（记录售出）时带进售出表单的客户；deposit = 本次交付这几张的定金，加涉及委托还没抵扣的旧版整次定金；
 * prices = 价格已定的几张（填了价格，或定金即全款），不再问价；due = 其中还要收尾款的几张。
 * 没填价格且所在委托还有旧版整次定金的分不到单张，照常填 */
export interface Delivery {personId: string; name: string; deposit: string; prices: Record<string, string>; due: Record<string, string>}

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

export interface Hold {name: string; paid: boolean}
/** 已找到、尚未交付的副本 → 客户称呼与定金是否已结：带「已预定」标签，不能上架。
 *  定金已结 = 这张记了定金（大于 0），或所在委托还有没抵扣的旧版整次定金；记下定金即视为已收（2026-12-07 用户定案）。 */
export function reservedBy(doc: Reservations): Map<string, Hold> {
  return new Map(doc.people.flatMap(p => p.orders.flatMap(o => o.items.filter(i => i.status === 'found' && i.recordId)
    .map(i => [i.recordId!, {name: p.name, paid: Number(i.deposit || 0) > 0 || (!o.depositSaleId && Number(o.deposit || 0) > 0)}] as const))));
}

const norm = (s: string) => s.normalize('NFKC').toLocaleLowerCase().replace(/[\s'’"“”·・.,，。!！?？:：\-–—_()（）[\]【】]/g, '');

/** 新增专辑时找待找条目：专辑名一致，且艺人一致（条目没写艺人时只比专辑名）。客户的委托优先，其次自己想要的。
 *  已记为找到、还没入库关联的（点圆圈先记的）也算，入库时正好关联上 */
/** 还没关联库里副本的：待找，或已记为找到但还没入库 */
export const unlinked = (i: ReserveItem) => i.status === 'wanted' || (i.status === 'found' && !i.recordId);

export function matchWanted(doc: Reservations, title: string, artist: string): {personId: string; name: string; item: ReserveItem} | null {
  const t = norm(title), a = norm(artist);
  if (!t) return null;
  const hit = (item: ReserveItem) => unlinked(item) && norm(item.title) === t && (!item.artist || norm(item.artist) === a);
  for (const person of doc.people) for (const item of itemsOf(person)) if (hit(item)) return {personId: person.id, name: person.name, item};
  const mine = doc.mine.find(hit);
  return mine ? {personId: ME, name: '我', item: mine} : null;
}

/** 交付这些副本时抵扣的定金（服务端 deliver 同口径） */
export function deliveryOf(person: ReservePerson, recordIds: string[]): Delivery {
  const ids = new Set(recordIds);
  let deposit = 0;
  const prices: Record<string, string> = {}, due: Record<string, string> = {};
  for (const o of person.orders) {
    const hits = o.items.filter(i => i.status === 'found' && ids.has(i.recordId!));
    if (!hits.length) continue;
    deposit += hits.reduce((sum, i) => sum + Number(i.deposit ?? 0), 0);
    const whole = o.depositSaleId ? 0 : Number(o.deposit) || 0;
    deposit += whole;
    for (const i of hits) {
      const price = i.price ?? (!whole && Number(i.deposit) > 0 ? i.deposit : undefined);
      if (price === undefined) continue;
      prices[i.recordId!] = price;
      const rest = Number(price) - Number(i.deposit ?? 0);
      if (i.price !== undefined && rest > 0) due[i.recordId!] = rest.toFixed(2);
    }
  }
  return {personId: person.id, name: person.name, deposit: deposit.toFixed(2), prices, due};
}

/** 库存里选中的副本按客户分开：已预定的归各自客户交付，其余照常售出。组按首次出现，组内保持勾选顺序。 */
export function splitByCustomer(doc: Reservations, ids: string[]): {deliveries: {person: ReservePerson; ids: string[]}[]; rest: string[]} {
  const owner = new Map(doc.people.flatMap(p => itemsOf(p).filter(i => i.status === 'found' && i.recordId).map(i => [i.recordId!, p] as const)));
  const groups = new Map<string, {person: ReservePerson; ids: string[]}>();
  const rest: string[] = [];
  for (const id of ids) {
    const person = owner.get(id);
    if (!person) { rest.push(id); continue; }
    const group = groups.get(person.id);
    if (group) group.ids.push(id); else groups.set(person.id, {person, ids: [id]});
  }
  return {deliveries: [...groups.values()], rest};
}

/** 这些副本全是同一位客户的预定时按交付登记，从库存、详情售出都抵扣定金 */
export function deliveryFor(doc: Reservations, ids: string[]): Delivery | undefined {
  const {deliveries, rest} = splitByCustomer(doc, ids);
  return deliveries.length === 1 && !rest.length ? deliveryOf(deliveries[0].person, ids) : undefined;
}

/** 一次委托的定金：合计（逐张 + 旧版整次）、其中已抵扣的、还没定定金的张数（没交付的）、旧版整次那一笔（legacy，单独列出，
 * 免得分到每张后忘了清空而被看成重复算了一次，2026-12-08 用户反馈） */
export function orderDeposit(o: ReserveOrder) {
  const legacy = Number(o.deposit) || 0;
  let total = legacy, used = o.depositSaleId ? legacy : 0, unset = 0;
  for (const i of o.items) {
    if (i.deposit === undefined) { if (i.status !== 'delivered') unset++; continue; }
    total += Number(i.deposit);
    if (i.status === 'delivered') used += Number(i.deposit);
  }
  return {total, used, unset, legacy};
}


export const itemLabel = (i: Pick<ReserveItem, 'title' | 'artist'>) => [i.title, i.artist].filter(Boolean).join(' — ');

export function reserveAct(revision: number, action: string, payload: Record<string, unknown>) {
  return api<Reservations>('reservations', {action, expectedRevision: revision, ...payload});
}

/** 比较艺人名：忽略大小写、多余空格和开头的 The（服务端 artist_browse._bare 同口径） */
export const bareName = (s: string) => s.toLocaleLowerCase().replace(/\s+/g, ' ').trim().replace(/^the /, '');
/** 名字正好是艺人时要不要直接进他的作品：结果里有别的艺人的同名专辑（搜「Rust in Peace」要的是 Megadeth 的专辑，
 *  不是同名致敬乐队）就先不进；但结果里本来就有这位艺人自己的作品时照样进（搜「Kate Bush」，翻唱专辑也叫 Kate Bush）。 */
export const openArtistFirst = (query: string, hits: {title: string; artist: string}[]) => {
  const q = bareName(query);
  return hits.some(h => bareName(h.artist) === q) || !hits.some(h => bareName(h.title) === q);
};

/** 自动整理：同一位艺人的专辑排在一起。组按艺人第一次出现的先后，组内保持原顺序；只调显示顺序，不改存的顺序。
 *  没写艺人的（手动只填了名字）各自成组。 */
export function byArtist<T extends {artist: string}>(items: T[]): {artist: string; items: T[]}[] {
  const groups = new Map<string, {artist: string; items: T[]}>();
  items.forEach((item, i) => {
    const key = bareName(item.artist) || `\0${i}`;
    const g = groups.get(key);
    if (g) g.items.push(item); else groups.set(key, {artist: item.artist.trim(), items: [item]});
  });
  return [...groups.values()];
}

/** 「找到了」时库里可直接关联的副本：在库 / 在途、没在上架（服务端拒绝关联已上架的）、还没关联到任何预定。排序：上次取消关联的那张，专辑名一致的，同一艺人的其他专辑。
 *  取消关联后再找回、或先入库后想起有人预定时用（2026-12-08）。 */
export function stockMatches(doc: Reservations, records: AlbumRecord[], item: Pick<ReserveItem, 'title' | 'artist' | 'lastRecordId'>): AlbumRecord[] {
  const t = norm(item.title), a = norm(item.artist);
  const linked = new Set([...doc.mine, ...doc.people.flatMap(p => p.orders.flatMap(o => o.items))].map(i => i.recordId).filter(Boolean));
  const rank = (r: AlbumRecord) => r.id === item.lastRecordId ? 0
    : t && norm(r.title) === t && (!a || norm(r.artist) === a) ? 1 : a && norm(r.artist) === a ? 2 : 9;
  return records.filter(r => ['overseas', 'transit', 'domestic'].includes(r.status) && !r.listed && !linked.has(r.id) && rank(r) < 9)
    .sort((x, y) => rank(x) - rank(y));
}

/** 经 Agent 加入的条目在说明行末尾带一句「经 ChatGPT」 */
export const viaLabel = (item: {via?: string}) => item.via ? '经 ' + item.via.replace(/^MCP · /, '') : '';
