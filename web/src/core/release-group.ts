// 同版多地区：同条码 / 同编号、同厂牌、同介质，只差发行国家或日期的几个候选，实物通常无法区分。
// 用户可按「同一版」保存：绑定其中一个作代表（曲目、封面照常），只记共有资料，地区写成「未细分」并保留全部候选。
import {normalizeCatno} from './lookup';
import {reportedMedium} from './medium';
import {regionName, releaseRegion} from './release-metadata';
import type {ReleaseCandidate, ReleaseInfo} from './album-types';

const digits = (s?: string) => (s || '').replace(/\D/g, '');
const loose = (s?: string) => (s || '').trim().toLowerCase();

/** 判断「看不出区别」的键：条码与编号至少有一项，且厂牌、介质、名称都一致。 */
function sameKey(c: ReleaseCandidate): string {
  const i = c.releaseInfo;
  const code = digits(i.barcode), catno = normalizeCatno(i.catalogNumber || '');
  if (!code && !catno) return '';
  return [code, catno, loose(i.label), reportedMedium(i) || '', loose(c.title)].join('|');
}

/** 候选里最大的一组「只差地区 / 日期」的版本（至少 2 个且地区或日期确有不同）；没有则空数组。 */
export function indistinctGroup(candidates: ReleaseCandidate[]): ReleaseCandidate[] {
  const groups = new Map<string, ReleaseCandidate[]>();
  for (const c of candidates) {
    const key = sameKey(c);
    if (key) groups.set(key, [...groups.get(key) ?? [], c]);
  }
  let best: ReleaseCandidate[] = [];
  for (const list of groups.values()) {
    const differs = new Set(list.map(c => `${c.releaseInfo.country || ''}|${c.releaseInfo.releaseDate || ''}`)).size > 1;
    if (list.length >= 2 && differs && list.length > best.length) best = list;
  }
  return best;
}

/** 几个日期共同的部分（年 / 年-月）；完全不同年时取最早的年份。 */
export function commonDate(dates: string[]): string {
  const known = dates.map(d => d.trim()).filter(Boolean).sort();
  if (!known.length) return '';
  if (known.every(d => d === known[0])) return known[0];
  const month = known[0].slice(0, 7);
  if (/^\d{4}-\d{2}$/.test(month) && known.every(d => d.startsWith(month))) return month;
  return known[0].slice(0, 4);
}

const codesOf = (group: ReleaseCandidate[]) =>
  [...new Set(group.map(c => (c.releaseInfo.country || '').trim().toUpperCase()).filter(Boolean))];

/** 代表版本的资料 → 「同版多地区」资料：清空发行国家，记下候选地区与其余条目，日期只留共有部分。 */
export function mergeGroup(info: ReleaseInfo, representative: ReleaseCandidate, group: ReleaseCandidate[]): ReleaseInfo {
  return {...info, country: '', releaseDate: commonDate(group.map(c => c.releaseInfo.releaseDate || '')),
    regionCandidates: codesOf(group).join(' / '),
    alternateReleaseIds: group.filter(c => c.id !== representative.id).map(c => c.id).join(' / ')};
}

/** 日版 / 外版的归类：全是日本才算日版，全不是日本才算外版，混合时不归类。 */
export function groupPressing(group: ReleaseCandidate[]): string {
  if (group.some(c => !(c.releaseInfo.country || '').trim())) return '';
  const regions = new Set(codesOf(group).map(code => releaseRegion(code)));
  return regions.size === 1 ? [...regions][0] : '';
}

/** 详情里的地区文字：「未细分（澳大利亚 / 英国 / 美国）」；不是同版多地区时返回空串。 */
export function undeterminedRegion(info?: ReleaseInfo | null): string {
  const codes = (info?.regionCandidates || '').split('/').map(s => s.trim()).filter(Boolean);
  return codes.length ? `未细分（${codes.map(regionName).join(' / ')}）` : '';
}
