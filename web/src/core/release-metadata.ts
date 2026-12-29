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
/** 展示发行地区全称；旧「外版」不代表具体地区，不能据此猜填国家。 */
export function displayRegion(country?: string, oldPressing?: string, candidates?: string): string {
  const code = regionCode(country);
  if (country?.trim()) return code && code !== 'XU' ? regionName(code) : UNKNOWN_REGION;
  const codes = [...new Set((candidates || '').split('/').map(regionCode).filter(x => x && x !== 'XU'))];
  if (codes.length > 3) return '多地区';
  if (codes.length) return codes.map(regionName).join(' / ');
  if (oldPressing === '日版') return '日本（待核对）';
  return oldPressing === '外版' ? UNKNOWN_REGION : '';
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
