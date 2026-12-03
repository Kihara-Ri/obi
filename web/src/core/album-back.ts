// 灯箱「封底」要印的内容：从副本和已核对的发行资料里取，不编造。
// 未核对时只给实物能确定的信息（介质、包装、年份），曲目、条码、编号一律不出现。
import type {AlbumRecord} from './album-types';
import {formatPackagingName, packagingDisplay} from './album-packaging';
import {isDigitalReference, releaseNeedsReview} from './release-source';
import {physicalReleaseDate} from './release-metadata';
import {recordMedium} from './medium';
import {trackDiscs, trackDuration, trackNo} from './tracklist';

export interface BackTrack {no: string; title: string; duration: string}
export interface AlbumBackFacts {
  pending: boolean;
  year: string;
  tracks: BackTrack[];
  /** 实物信息：「CD · 塑料盒」 */
  physical: string;
  barcode: string;
  /** 「编号 · 厂牌」 */
  imprint: string;
  /** 「℗ 1971 · 6 首 · 46:44」 */
  summary: string;
}

export interface BackSide {side: string; tracks: BackTrack[]}
/** 黑胶曲目按面分组（编号 A1 / B2，多碟带「1-」前缀，分面后去掉）；有一首认不出面就返回 null，封底退回单列。 */
export function trackSides(tracks: BackTrack[]): BackSide[] | null {
  const sides: BackSide[] = [];
  for (const t of tracks) {
    const m = /^(?:\d+-)?(([A-Z])\d*)$/i.exec(t.no);
    if (!m) return null;
    const side = m[2].toUpperCase();
    const track = {...t, no: m[1]};   // 面字母已能分碟，去掉「1-」前缀
    const last = sides[sides.length - 1];
    if (last?.side === side) last.tracks.push(track); else sides.push({side, tracks: [track]});
  }
  return sides.length > 1 ? sides : null;
}

export function albumYear(r: AlbumRecord): string {
  const y = (r.releaseYear || physicalReleaseDate(r.releaseInfo)).trim().slice(0, 4);
  return /^\d{4}$/.test(y) ? y : '';
}

/** 已核对发行版的编号（只取第一个，资料里偶有「A / A / A」重复）；未核对一律空。 */
export function albumCatalog(r: AlbumRecord): string {
  if (isDigitalReference(r.releaseInfo) || releaseNeedsReview(r.releaseInfo)) return '';
  return (r.releaseInfo?.catalogNumber || '').split(/\s*[/／,，]\s*/)[0].trim();
}

export function albumBackFacts(r: AlbumRecord): AlbumBackFacts {
  const pending = isDigitalReference(r.releaseInfo) || releaseNeedsReview(r.releaseInfo);
  const info = r.releaseInfo;
  const year = albumYear(r);
  const medium = recordMedium(info) === 'vinyl' ? '黑胶' : 'CD';
  const pkg = formatPackagingName(r.version, r.packaging);
  const physical = [medium, pkg && pkg !== '待核对' ? packagingDisplay(pkg).name : ''].filter(Boolean).join(' · ');
  if (pending || !info) return {pending: true, year, tracks: [], physical, barcode: '', imprint: '', summary: ''};

  const discs = trackDiscs(info);
  const multi = discs.length > 1;
  let totalMs = 0;
  let timed = true;
  const tracks = discs.flatMap(d => d.tracks.map(t => {
    if (typeof t.lengthMs === 'number' && t.lengthMs > 0) totalMs += t.lengthMs; else timed = false;
    return {no: multi ? `${d.position}-${trackNo(t)}` : trackNo(t), title: t.title, duration: trackDuration(t.lengthMs) || ''};
  }));
  const total = timed && tracks.length ? totalDuration(totalMs) : '';
  return {
    pending: false, year, tracks, physical,
    barcode: (info.barcode || '').trim(),
    imprint: [info.catalogNumber, info.label].map(v => (v || '').trim()).filter(Boolean).join(' · '),
    summary: [year ? `℗ ${year}` : '', tracks.length ? `${tracks.length} 首` : '', total].filter(Boolean).join(' · '),
  };
}

/** 总时长：超过一小时写成 1:02:05 */
function totalDuration(ms: number): string {
  const s = Math.round(ms / 1000);
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = String(s % 60).padStart(2, '0');
  return h ? `${h}:${String(m).padStart(2, '0')}:${sec}` : `${m}:${sec}`;
}
