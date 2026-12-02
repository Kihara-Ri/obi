// 艺人作品目录的收藏状态：副本与作品怎么对应、哪些作品已收藏、哪些待确认。
// 已收藏只认精确对应：手动确认的关联，或副本的 MusicBrainz 发行版 / 条码唯一所属的作品（服务端现算，state='release'）。
// 标题只用来提出「待确认」：专辑名严格相同且只对上一部作品，才挂到那部作品上请用户确认；不按标题算已收藏。
import {strictTitle} from './artists';
import type {ArtistWork, CollectionRecord, CopyCheck, WorkLinkInfo} from './artists';

export type WorkStatus = 'owned' | 'was' | 'pending' | 'none';

export interface LinkedCopy { record: CollectionRecord; link: WorkLinkInfo }

/** 待确认的一张副本：changed = 原先确认过、后来副本改名或艺人换绑；check = 发行版 / 条码核对到哪一步（说明为什么没能自动对上）。 */
export interface PendingCopy { record: CollectionRecord; changed: boolean; check: CopyCheck }

export interface WorkOwnership {
  status: WorkStatus;
  copies: LinkedCopy[];
  pending: PendingCopy[];
}

export interface OwnershipView {
  byWork: Map<string, WorkOwnership>;
  /** 没有对应到目录里任何作品的副本（含待确认的；目录未读完时，对应到未读部分的不算）。 */
  unlinked: CollectionRecord[];
  ownedWorks: number;
  pendingWorks: number;
}

const EXACT = new Set<WorkLinkInfo['state']>(['confirmed', 'release']);

export const isExact = (link: WorkLinkInfo | undefined): boolean => !!link && EXACT.has(link.state);

export function workOwnership(works: ArtistWork[], records: CollectionRecord[],
                              links: Record<string, WorkLinkInfo>, complete: boolean,
                              checks: Record<string, CopyCheck> = {}): OwnershipView {
  const known = new Set(works.map(w => w.mbid));
  const byTitle = new Map<string, ArtistWork[]>();
  for (const w of works) byTitle.set(strictTitle(w.title), [...byTitle.get(strictTitle(w.title)) ?? [], w]);
  const copies = new Map<string, LinkedCopy[]>();
  const pending = new Map<string, PendingCopy[]>();
  const unlinked: CollectionRecord[] = [];
  const push = <T>(map: Map<string, T[]>, key: string, item: T) => map.set(key, [...map.get(key) ?? [], item]);

  for (const record of records) {
    const link = links[record.id];
    if (link && isExact(link)) {
      if (known.has(link.releaseGroupMbid)) push(copies, link.releaseGroupMbid, {record, link});
      else if (complete) unlinked.push(record);
      continue;
    }
    unlinked.push(record);
    if (link && known.has(link.releaseGroupMbid)) {
      push(pending, link.releaseGroupMbid, {record, changed: true, check: checks[record.id] ?? 'none'});
      continue;
    }
    const sameTitle = byTitle.get(strictTitle(record.title)) ?? [];
    if (sameTitle.length === 1) push(pending, sameTitle[0].mbid, {record, changed: false, check: checks[record.id] ?? 'none'});
  }

  const byWork = new Map<string, WorkOwnership>();
  let ownedWorks = 0;
  let pendingWorks = 0;
  for (const w of works) {
    const c = copies.get(w.mbid) ?? [];
    const p = pending.get(w.mbid) ?? [];
    const status: WorkStatus = c.length ? (c.some(x => x.record.status !== 'sold') ? 'owned' : 'was')
      : p.length ? 'pending' : 'none';
    if (c.length) ownedWorks += 1;
    if (p.length) pendingWorks += 1;
    byWork.set(w.mbid, {status, copies: c, pending: p});
  }
  return {byWork, unlinked, ownedWorks, pendingWorks};
}
