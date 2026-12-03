// 发行版来源的单一事实来源：候选 id / 已确认 releaseInfo → 来源名、身份字段、资料库链接。
// 各页面不再写 `source === 'discogs' ? … : MusicBrainz` 的二选一；新增来源只改这里。
import type {ReleaseCandidate, ReleaseInfo} from '../types';
import {digitalFormat} from './medium';
import {regionCode} from './regions';

export type ReleaseSource = 'musicbrainz' | 'discogs' | 'deezer' | 'itunes' | 'ndl';

export const SOURCE_LABEL: Record<ReleaseSource, string> = {
  musicbrainz: 'MusicBrainz', discogs: 'Discogs', deezer: 'Deezer', itunes: 'iTunes', ndl: '国会图书馆',
};

/** 候选 id 前缀 → 来源（MusicBrainz 用裸 UUID）。 */
export function sourceOf(candidate: ReleaseCandidate | string): ReleaseSource {
  const id = typeof candidate === 'string' ? candidate : candidate.id;
  if (id.startsWith('discogs-')) return 'discogs';
  if (id.startsWith('deezer-')) return 'deezer';
  if (id.startsWith('itunes-')) return 'itunes';
  if (id.startsWith('ndl-')) return 'ndl';
  return 'musicbrainz';
}

const NO_IDENTITY: Partial<ReleaseInfo> = {
  musicBrainzReleaseId: '', discogsReleaseId: '', deezerId: '', itunesId: '', ndlBibId: '', manualRelease: '',
  regionCandidates: '', alternateReleaseIds: '', barcodeConfirmedByUser: '', pendingRelease: '', catalogKind: '',
};

/** 候选 → releaseInfo 的身份字段。除此之外的字段（名称 / 曲目 / 封面）不在这里决定。 */
export function identityFromCandidate(c: ReleaseCandidate): Partial<ReleaseInfo> {
  const identity = identityFromId(c.id);
  if (isDigitalReference({...c.releaseInfo, ...identity, catalogKind: c.releaseInfo.catalogKind})) identity.catalogKind = 'digital';
  return identity.ndlBibId && c.releaseInfo.barcodeConfirmedByUser === '1'
    ? {...identity, barcodeConfirmedByUser: '1'} : identity;
}

/** 只有 id 时同样能得到身份字段。 */
export function identityFromId(id: string): Partial<ReleaseInfo> {
  switch (sourceOf(id)) {
    case 'discogs': return {...NO_IDENTITY, discogsReleaseId: id.slice('discogs-'.length)};
    case 'deezer': return {...NO_IDENTITY, deezerId: id.slice('deezer-'.length)};
    case 'itunes': return {...NO_IDENTITY, itunesId: id.slice('itunes-'.length)};
    case 'ndl': return {...NO_IDENTITY, ndlBibId: id.slice('ndl-'.length)};
    default: return {...NO_IDENTITY, musicBrainzReleaseId: id};
  }
}

/** 已绑定的版本身份（与候选 id 同形），用于「当前是否已是这个版本」。 */
export function identityOf(info?: ReleaseInfo | null): string {
  if (!info) return '';
  return info.musicBrainzReleaseId
    || (info.discogsReleaseId ? 'discogs-' + info.discogsReleaseId : '')
    || (info.deezerId ? 'deezer-' + info.deezerId : '')
    || (info.itunesId ? 'itunes-' + info.itunesId : '')
    || (info.ndlBibId ? 'ndl-' + info.ndlBibId : '');
}

export function isDigitalReference(info?: ReleaseInfo | null): boolean {
  if (!info) return false;
  if (info.catalogKind === 'digital' || info.itunesId || info.deezerId) return true;
  const formats = info.media?.map(disc => disc.format).filter(Boolean);
  const reported = formats?.length ? formats : (info.format || '').split(' + ');
  return reported.every(digitalFormat);
}

export function releaseNeedsReview(info?: ReleaseInfo | null): boolean {
  return info?.pendingRelease === '1' || (!identityOf(info) || isDigitalReference(info)) && info?.manualRelease !== '1';
}

/** An adopted catalog entry contributes only physical facts supported by that source. */
export function copyReleaseInfo(c: ReleaseCandidate, details = c.releaseInfo): ReleaseInfo {
  const identity = identityFromCandidate(c);
  const info = {...details, ...identity, catalogKind: identity.catalogKind || details.catalogKind,
    country: regionCode(details.country)};
  if (!isDigitalReference(info)) return info;
  return {...info, catalogKind: 'digital', country: '', releaseDate: '', label: '', catalogNumber: '',
    packaging: '', discCount: '', edition: '', format: digitalFormat(info.format || '') ? '' : info.format,
    media: info.media?.map(disc => ({...disc, format: ''}))};
}

export function copyEvidence(info?: ReleaseInfo | null): Partial<ReleaseInfo> {
  if (!info) return {};
  const {matrix, extras, observations, countryOverride} = info;
  return {matrix, extras, observations, countryOverride};
}

/** 已绑定的资料库来源；不含手动录入。 */
export function boundSource(info?: ReleaseInfo | null): ReleaseSource | null {
  if (!info) return null;
  if (info.musicBrainzReleaseId) return 'musicbrainz';
  if (info.discogsReleaseId) return 'discogs';
  if (info.deezerId) return 'deezer';
  if (info.itunesId) return 'itunes';
  if (info.ndlBibId) return 'ndl';
  return null;
}

/** 来源显示名。旧的 `sourceName(info, isDiscogs)` 调用点一律改成只传 info。 */
export function sourceName(info?: ReleaseInfo | null): string {
  const source = boundSource(info);
  return source ? SOURCE_LABEL[source] : 'MusicBrainz';
}

/** 已确认版本的资料库页面。 */
export function sourceUrl(info?: ReleaseInfo | null): string {
  if (!info) return '';
  if (info.musicBrainzReleaseId) return 'https://musicbrainz.org/release/' + info.musicBrainzReleaseId;
  if (info.discogsReleaseId) return 'https://www.discogs.com/release/' + info.discogsReleaseId;
  if (info.deezerId) return 'https://www.deezer.com/album/' + info.deezerId;
  if (info.itunesId) return 'https://music.apple.com/album/' + info.itunesId;
  if (info.ndlBibId) return 'https://ndlsearch.ndl.go.jp/books/R100000002-I' + info.ndlBibId;
  return '';
}

/** 候选卡片上要标的资料库名：主来源在前，合并进来的同一版本（alsoIn）随后，去重。 */
export function candidateSources(c: Pick<ReleaseCandidate, 'id' | 'alsoIn'>): string[] {
  const names = [SOURCE_LABEL[sourceOf(c.id)], ...(c.alsoIn ?? []).map(r => SOURCE_LABEL[r.source as ReleaseSource] ?? r.source)];
  return [...new Set(names.filter(Boolean))];
}
