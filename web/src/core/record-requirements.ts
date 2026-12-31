// 专辑保存的必填口径（2026-12-08 定案），与服务端 server/record_requirements.py 同一套规则：
// 前端据此在底栏列出「还差 N 项」，服务端据此拒收缺项数据。顺序即表单从上到下的顺序。
import type {PackagingSpec, ReleaseInfo} from '../types';
import {confirmedPackagingName, packagingKind} from './album-packaging';
import {recordMedium, reportedMedium} from './medium';
import {identityOf, isDigitalReference} from './release-source';
import {VINYL_PACKAGING} from './vinyl';

export interface Need {
  key: 'release' | 'medium' | 'title' | 'artist' | 'region' | 'packaging' | 'obi' | 'price' | 'date' | 'location' | 'status';
  label: string;
  /** 点「还差」里的这一项时滚到并聚焦的元素 */
  anchor: string;
}
const NEED: Record<Need['key'], [string, string]> = {
  release: ['发行版', '#record-lookup'], medium: ['介质', '#record-medium'],
  title: ['专辑名', '#f-title'], artist: ['艺人', '#f-artist'], region: ['地区', '#record-region'],
  packaging: ['包装', '#record-packaging'], obi: ['侧标', '#record-obi'],
  price: ['买入金额', '#f-price'], date: ['买入日期', '#f-date'], location: ['购买渠道', '.shop-field'],
  status: ['入库位置', '#record-status'],
};
const need = (key: Need['key']): Need => ({key, label: NEED[key][0], anchor: NEED[key][1]});

export interface RequiredValues {
  title: string; artist: string; releaseInfo: ReleaseInfo;
  version: string; packaging: PackagingSpec | null; obi: string;
  price: string; date: string; location: string; status?: string;
}

/** 发行版已确定：绑定了资料库版本，或选了一种手动类型。 */
export const releaseSettled = (info: ReleaseInfo) => !!identityOf(info)
  || info.manualRelease === '1' || info.pendingRelease === '1' || info.unofficial === '1';

const codes = (text?: string) => (text || '').split('/').map(c => c.trim().toUpperCase()).filter(c => c && c !== 'XU');

/** 这张副本的地区代码；不知道返回 ''。人工选的优先；待核对 / 数字参考时资料库的地区不算这张实物的。 */
export function copyRegion(info: ReleaseInfo): string {
  const override = (info.countryOverride || '').toUpperCase();
  if (override) return override === 'XU' ? '' : override;
  if (info.pendingRelease === '1' || isDigitalReference(info)) return '';
  const country = (info.country || '').toUpperCase();
  if (country) return country === 'XU' ? '' : country;
  return codes(info.regionCandidates).join('/');
}

/** 已确认的实物包装名；黑胶副本上残留的 CD 预设（3D 结构不适用）不算，要重选（D-055）。 */
export function reviewedPackaging(v: Pick<RequiredValues, 'version' | 'packaging' | 'releaseInfo'>): string {
  const name = confirmedPackagingName(v.version, v.packaging, v.releaseInfo.packaging);
  if (recordMedium(v.releaseInfo) !== 'vinyl') return name;
  const kind = packagingKind(name);
  return kind === 'other' || VINYL_PACKAGING.some(p => p.value === kind) ? name : '';
}

export const obiChosen = (obi: string) => obi === '带侧标' || obi === '无侧标' || obi === '原无侧标';
/** 可能是日版（地区里含 JP）：侧标必须明确选。 */
export const maybeJapan = (info: ReleaseInfo) => copyRegion(info).split('/').includes('JP');
/** 这张副本的侧标：选过按选的；地区已知且不是日版默认「无侧标」（少数外版也带侧标，可改）；否则未定。 */
export function copyObi(obi: string, info: ReleaseInfo): string {
  if (obiChosen(obi)) return obi;
  return copyRegion(info) && !maybeJapan(info) ? '无侧标' : '';
}

/** 资料部分还缺的项。 */
export function metadataNeeds(v: RequiredValues): Need[] {
  const info = v.releaseInfo;
  const out: Need[] = [];
  if (!releaseSettled(info)) out.push(need('release'));
  if (!reportedMedium(info)) out.push(need('medium'));
  if (!v.title.trim()) out.push(need('title'));
  if (!v.artist.trim()) out.push(need('artist'));
  if (!copyRegion(info)) out.push(need('region'));
  if (!reviewedPackaging(v)) out.push(need('packaging'));
  if (!copyObi(v.obi, info)) out.push(need('obi'));
  return out;
}

/** 买入部分还缺的项（启用「购入记录」时）。金额 0 算已填。 */
export function purchaseNeeds(v: Pick<RequiredValues, 'price' | 'date' | 'location'>): Need[] {
  const out: Need[] = [];
  if (v.price.trim() === '') out.push(need('price'));
  if (!v.date.trim()) out.push(need('date'));
  if (!v.location.trim()) out.push(need('location'));
  return out;
}

/** 新建一张副本还缺的全部项。 */
export function newRecordNeeds(v: RequiredValues, modules: {acquisition: boolean; circulation: boolean}): Need[] {
  return [...metadataNeeds(v), ...(modules.acquisition ? purchaseNeeds(v) : []),
    ...(modules.circulation && !v.status ? [need('status')] : [])];
}
