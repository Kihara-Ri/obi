// 发行资料里有固定格式的几项：发行日期（年 / 年-月 / 年-月-日，与 MusicBrainz 同格式）、版本说明标签、碟数。
// 表单只通过这里读写，保证存下来的文字格式统一。

/** 发行日期拆成年月日；认不出的部分为空串 */
export interface DateParts {y: string; m: string; d: string}
export function parseReleaseDate(text?: string | null): DateParts {
  const hit = /^\s*(\d{4})(?:[-/.年](\d{1,2})(?:[-/.月](\d{1,2}))?)?/.exec(text || '');
  if (!hit) return {y: '', m: '', d: ''};
  const pad = (s?: string) => s ? s.padStart(2, '0') : '';
  return {y: hit[1], m: pad(hit[2]), d: hit[2] ? pad(hit[3]) : ''};
}
/** 年月日拼回 YYYY[-MM[-DD]]；没年份返回空串，日超出当月天数时截到月底 */
export function formatReleaseDate({y, m, d}: DateParts): string {
  if (!y) return '';
  if (!m) return y;
  if (!d) return `${y}-${m}`;
  const day = Math.min(Number(d), daysIn(y, m));
  return `${y}-${m}-${String(day).padStart(2, '0')}`;
}
export const daysIn = (y: string, m: string) => new Date(Number(y) || 2000, Number(m), 0).getDate();
/** 显示用：1999年11月20日；发行日期一律带年份 */
export function releaseDateText(text?: string | null): string {
  const {y, m, d} = parseReleaseDate(text);
  if (!y) return (text || '').trim();
  return [y + '年', m && Number(m) + '月', m && d && Number(d) + '日'].filter(Boolean).join('');
}
/** 年份选项：今年往前到 1900 */
export function releaseYears(now = new Date()): string[] {
  const top = now.getFullYear() + 1;
  return Array.from({length: top - 1899}, (_, i) => String(top - i));
}

/** 版本说明常用标签：存中文名；认得资料库（Discogs / MusicBrainz）的英文写法 */
export const EDITION_TAGS: {label: string; aliases: string[]}[] = [
  {label: '初回限定', aliases: ['初回', '初回盤', '初回限定盤', 'first press', 'first pressing']},
  {label: '通常盘', aliases: ['通常盤', '通常']},
  {label: '限定版', aliases: ['limited edition', 'limited', '限定', '限定盤']},
  {label: '再版', aliases: ['reissue', 'repress', 're-issue', '再発', '再発盤']},
  {label: '重制', aliases: ['remastered', 'remaster', 'リマスター']},
  {label: '宣传盘', aliases: ['promo', 'promotional', '見本盤', '非卖品', '非売品']},
  {label: '豪华版', aliases: ['deluxe edition', 'deluxe']},
  {label: '纪念版', aliases: ['anniversary edition', 'anniversary']},
];
const tagOf = (token: string) => {
  const t = token.trim().toLowerCase();
  return EDITION_TAGS.find(tag => tag.label.toLowerCase() === t || tag.aliases.includes(t))?.label;
};
/** 拆成认得的标签（按 EDITION_TAGS 顺序）+ 其余补充文字 */
export function parseEdition(text?: string | null): {tags: string[]; extra: string} {
  const tokens = (text || '').split(/[,，、;；/]+/).map(s => s.trim()).filter(Boolean);
  const found = new Set<string>(); const rest: string[] = [];
  for (const token of tokens) { const tag = tagOf(token); if (tag) found.add(tag); else rest.push(token); }
  return {tags: EDITION_TAGS.map(t => t.label).filter(l => found.has(l)), extra: rest.join('、')};
}
/** 标签 + 补充文字合成一句，统一用「、」分隔 */
export function joinEdition(tags: string[], extra: string): string {
  const order = EDITION_TAGS.map(t => t.label);
  return [...order.filter(l => tags.includes(l)), ...extra.split(/[,，、;；]+/).map(s => s.trim()).filter(Boolean)].join('、');
}

/** 碟数：1–20 的整数文字；认不出返回空串 */
export const DISC_MAX = 20;
export function discCountOf(text?: string | number | null): number {
  const n = parseInt(String(text ?? ''), 10);
  return n >= 1 && n <= DISC_MAX ? n : 0;
}
