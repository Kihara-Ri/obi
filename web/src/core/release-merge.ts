// 查询结果去重：资料库里常有同一张实物被录成几条（日期一条写到月、一条写到日；一条缺编号…）。
// 规则：两条候选里「都写了的每一项都一致」（日期按精度，1994-04 与 1994-04-05 一致），且条码或编号至少一项相同 → 合成一张卡。
// 显示信息最全的那条（选它就绑定它），空着的项用其它条补上；它们的来源并进 alsoIn。
// 只要有一项真的矛盾（地区不同、厂牌不同…）就不合并。一条能并进两组时（比如没写地区，美国、加拿大各一组）也不合并。
import {normalizeCatno} from './lookup';
import {reportedMedium} from './medium';
import {isDigitalReference, sourceOf} from './release-source';
import {regionCode} from './regions';
import type {ReleaseCandidate, ReleaseInfo} from './album-types';

const digits = (s?: string) => (s || '').replace(/\D/g, '');
const loose = (s?: string) => (s || '').trim().toLowerCase().replace(/\s+/g, ' ');

/** 参与比较的各项（取规范化后的值，空串 = 没写） */
function facts(c: ReleaseCandidate): Record<string, string> {
  const i = c.releaseInfo;
  return {
    barcode: digits(i.barcode), catno: normalizeCatno(i.catalogNumber || ''), label: loose(i.label),
    medium: reportedMedium(i) || '', title: loose(c.title), country: regionCode(i.country), date: (i.releaseDate || '').trim(),
    packaging: loose(i.packaging), edition: loose(i.edition), discs: String(i.discCount ?? '').trim(),
  };
}
const dateFits = (a: string, b: string) => !a || !b || a.startsWith(b) || b.startsWith(a);
/** 两组资料没有矛盾，且条码或编号确有一项相同 */
function compatible(a: Record<string, string>, b: Record<string, string>): boolean {
  if (!(a.barcode && a.barcode === b.barcode) && !(a.catno && a.catno === b.catno)) return false;
  return Object.keys(a).every(k => k === 'date' ? dateFits(a.date, b.date) : !a[k] || !b[k] || a[k] === b[k]);
}
/** 合并后的资料：每项取已写的那个，日期取更细的 */
function union(a: Record<string, string>, b: Record<string, string>): Record<string, string> {
  const out = {...a};
  for (const k of Object.keys(b)) if (k === 'date' ? b.date.length > a.date.length : !a[k] && b[k]) out[k] = b[k];
  return out;
}
const richness = (c: ReleaseCandidate) => Object.values(facts(c)).reduce((n, v) => n + (v ? 1 + v.length / 100 : 0), 0)
  + (c.releaseInfo.media?.length ? 1 : 0);
const mergeable = (c: ReleaseCandidate) => !isDigitalReference(c.releaseInfo) && !c.id.startsWith('itunes-') && !c.id.startsWith('deezer-');

/** 只补空字段（日期取更细的） */
function fillInfo(base: ReleaseInfo, other: ReleaseInfo): ReleaseInfo {
  const out = {...base};
  for (const [key, value] of Object.entries(other)) {
    const k = key as keyof ReleaseInfo; const prior = out[k];
    if (k === 'releaseDate') { if (typeof value === 'string' && value.length > (prior as string || '').length && dateFits(value, prior as string || '')) out.releaseDate = value; continue; }
    if ((!prior || Array.isArray(prior) && !prior.length) && value) Object.assign(out, {[k]: value});
  }
  return out;
}

/** 合并后的候选；`folded` 是被并进来的条目数（显示「N 条记录」） */
export type MergedCandidate = ReleaseCandidate & {folded?: number};

export function collapseSame(candidates: ReleaseCandidate[]): MergedCandidate[] {
  const order = new Map(candidates.map((c, i) => [c, i]));
  const clusters: {members: ReleaseCandidate[]; facts: Record<string, string>}[] = [];
  const loose: ReleaseCandidate[] = [];
  // 信息多的先落位，少的再找归属
  for (const c of [...candidates].sort((a, b) => richness(b) - richness(a) || order.get(a)! - order.get(b)!)) {
    if (!mergeable(c)) { loose.push(c); continue; }
    const f = facts(c);
    const fits = clusters.filter(k => compatible(k.facts, f));
    if (fits.length === 1) { fits[0].members.push(c); fits[0].facts = union(fits[0].facts, f); }
    else clusters.push({members: [c], facts: f});
  }
  const placed = clusters.map(({members: [head, ...rest]}) => {
    const at = Math.min(...[head, ...rest].map(m => order.get(m)!));
    if (!rest.length) return {c: head as MergedCandidate, at};
    const seen = new Set([head.id, ...(head.alsoIn ?? []).map(a => a.id)]);
    const alsoIn = [...(head.alsoIn ?? [])];
    for (const m of rest) for (const ref of [{id: m.id, source: sourceOf(m), url: m.url}, ...(m.alsoIn ?? [])]) {
      if (!seen.has(ref.id)) { seen.add(ref.id); alsoIn.push(ref); }
    }
    const info = rest.reduce((acc, m) => fillInfo(acc, m.releaseInfo), head.releaseInfo);
    return {c: {...head, releaseInfo: info, alsoIn, cover: head.cover || rest.find(m => m.cover)?.cover,
      coverSmall: head.coverSmall || rest.find(m => m.coverSmall)?.coverSmall, folded: rest.length} as MergedCandidate, at};
  });
  // 回到原来的排序（每组按其中最靠前的一条）
  return [...placed, ...loose.map(c => ({c: c as MergedCandidate, at: order.get(c)!}))].sort((a, b) => a.at - b.at).map(p => p.c);
}
