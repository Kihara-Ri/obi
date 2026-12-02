import type {AlbumRecord, ModuleFlags, SortMode} from '../types';
import {searchScore} from './search';
import {releasePending} from './lookup';

export function shelfRecords(records: AlbumRecord[], {page, query, sort, flip, shelfFilter, modules}: {
  page: string; query: string; sort: SortMode; flip: boolean; shelfFilter: string; modules: ModuleFlags;
}): AlbumRecord[] {
  // 'pending'：统计卡「N 张未核对版本」就地筛出还没核对发行版的专辑（不依赖交易模块）
  let results = page !== 'trash' && shelfFilter === 'pending' ? records.filter(releasePending)
    : modules.trading && page !== 'trash' && shelfFilter !== 'all'
      ? records.filter(record => !!record.listed === (shelfFilter === 'listed'))
      : [...records];
  // 服务端按插入顺序返回副本，编辑和恢复备份都保留顺序，同秒录入也能区分先后。
  const q = query.trim().toLocaleLowerCase();
  if (sort === 'added' || (sort === 'new' && !q && modules.acquisition)) results.reverse();
  if (q) {
    const hits = results.map(record => ({record, score: searchScore(record, q)})).filter(hit => hit.score > 0);
    if (sort !== 'added') hits.sort((a, b) => b.score - a.score);
    results = hits.map(hit => hit.record);
  }
  if (sort === 'listed') {
    return results.sort((a, b) => {
      if (a.listingOrder === undefined) return b.listingOrder === undefined ? 0 : 1;
      if (b.listingOrder === undefined) return -1;
      return flip ? a.listingOrder - b.listingOrder : b.listingOrder - a.listingOrder;
    });
  }
  if (q || sort === 'added') return results;
  if (sort === 'new' && modules.acquisition) {
    // 稳定排序：日期相同的副本维持上面的录入倒序；没有买入日期的记录始终在最后。
    return results.sort((a, b) => {
      const aDay = a.date?.slice(0, 10) || '';
      const bDay = b.date?.slice(0, 10) || '';
      return flip ? (aDay || '9999').localeCompare(bDay || '9999') : bDay.localeCompare(aDay);
    });
  }
  return results.sort((a, b) => sort === 'cost'
    ? ((b.cost === null ? -1 : Number(b.cost)) - (a.cost === null ? -1 : Number(a.cost)))
    : sort === 'artist' ? a.artist.localeCompare(b.artist)
      : b.createdAt.localeCompare(a.createdAt));
}
