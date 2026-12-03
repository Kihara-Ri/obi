import type {ReleaseInfo} from './album-types';
import {regionCode, regionName} from './regions';
import {isDigitalReference} from './release-source';
export {regionName} from './regions';

/** MusicBrainz sometimes brackets an editorially supplied release title. */
export function displayReleaseTitle(raw: string): string {
  const title = raw.trim();
  return /^\[[^\[\]]+\]$/.test(title) ? title.slice(1, -1).trim() : title;
}

/** JP/non-JP is the existing copy classification; retain the real country code in storage. */
export function releaseRegion(country?: string, oldPressing?: string): string {
  const code = regionCode(country);
  if (country?.trim()) return code && code !== 'XW' && code !== 'XU' ? (code === 'JP' ? '日版' : '外版') : '';
  return oldPressing === '日版' || oldPressing === '外版' ? oldPressing : '';
}

export const UNKNOWN_REGION = '地区待核对';
const EDITION_NAMES: Record<string, string> = {
  JP: '日版', US: '美版', GB: '英版', UK: '英版', DE: '德版', FR: '法版', KR: '韩版', CN: '内地版',
  HK: '港版', TW: '台版', XE: '欧版', AU: '澳版', XW: '全球版',
};
const editionName = (code: string) => EDITION_NAMES[code] ?? regionName(code) + '版';
/** 列表 / 标签里的地区：有发行国家时写成日版 / 美版 / 德版…；同版多地区（candidates，「 / 」分隔）写成「澳/英/美版」，
 *  超过三个写「多地区版」；都没有时退回旧的日版 / 外版。 */
export function displayRegion(country?: string, oldPressing?: string, candidates?: string): string {
  const code = regionCode(country);
  if (country?.trim()) return code && code !== 'XU' ? editionName(code) : UNKNOWN_REGION;
  const codes = (candidates || '').split('/').map(regionCode).filter(x => x && x !== 'XU');
  if (codes.length > 3) return '多地区版';
  if (codes.length) return [...new Set(codes.map(c => editionName(c).replace(/版$/, '')))].join('/') + '版';
  return releaseRegion(undefined, oldPressing);
}

export function copyPressing(info?: ReleaseInfo | null, legacy?: string): string {
  if (info?.countryOverride) return releaseRegion(info.countryOverride);
  if (isDigitalReference(info) || info?.pendingRelease === '1') return '';
  if (info?.regionCandidates) {
    const kinds = new Set(info.regionCandidates.split('/').map(code => releaseRegion(code)));
    return kinds.size === 1 ? [...kinds][0] : '';
  }
  return releaseRegion(info?.country, legacy);
}

export function displayCopyRegion(info?: ReleaseInfo | null, legacy?: string): string {
  if (info?.countryOverride) return displayRegion(info.countryOverride);
  if (isDigitalReference(info) || info?.pendingRelease === '1') return UNKNOWN_REGION;
  return displayRegion(info?.country, legacy, info?.regionCandidates);
}

export const physicalReleaseDate = (info?: ReleaseInfo | null) => isDigitalReference(info) ? '' : info?.releaseDate || '';


/** 资料库的唱片编号常被重复拼接（A / A / A）：去重后最多显示两个，其余折成 +N。 */
export function dedupeCatalog(raw?: string): string {
  const parts = [...new Set((raw ?? '').split('/').map(x => x.trim()).filter(Boolean))];
  return parts.length > 2 ? `${parts.slice(0, 2).join(' / ')} +${parts.length - 2}` : parts.join(' / ');
}
