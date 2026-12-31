// 数字 / 日期 / 金额格式化，全部纯函数。
import {paidOf} from './purchase';
import type {AlbumRecord} from '../types';

export const today = (): string => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

export const yesterday = (): string => {
  const d = new Date(Date.now() - 86400000);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

export const fmt = (v: unknown): string =>
  v === null || v === undefined || v === '' ? '—'
    : Number(v).toLocaleString('zh-CN', {minimumFractionDigits: 2, maximumFractionDigits: 2});

export const fmtJPY = (v: unknown): string =>
  v === null || v === undefined || v === '' ? '—'
    : Number(v).toLocaleString('zh-CN', {maximumFractionDigits: 0});

export const yuan = (v: unknown): string =>
  v === null || v === undefined || v === '' ? '—' : `¥${fmt(v)}`;

// 单张专辑上的成本文字；buyCost 不含待折算的运费，不参与利润和合计
export const costLabel = (r: Pick<AlbumRecord, 'cost' | 'buyCost'>): string =>
  r.cost !== null && r.cost !== '' ? `成本 ${yuan(r.cost)}`
    : r.buyCost ? `成本 ${yuan(r.buyCost)}　运费待折算` : '成本待补';

// 日元成本近似值（精确到 0.1），列表中显示在日元价格右侧
export const rmb = (v: unknown): string =>
  v === null || v === undefined || v === '' ? '' : `≈ ¥${Number(Number(v).toFixed(1))}`;

// 按实付（金额 + 买入运费 − 优惠）折算
export const jpyCost = (r: AlbumRecord): number | null =>
  r.currency === 'JPY' && r.rate && r.price !== '' ? paidOf(r.price, r.buyPostage, r.coupon)! * Number(r.rate) / 100 : null;

export const sum = <T,>(xs: T[], key: keyof T & string): number =>
  xs.reduce((n, x) => n + Number((x as Record<string, unknown>)[key] || 0), 0);

export const daysSince = (d?: string): number =>
  d ? Math.max(0, Math.round((new Date(today()).getTime() - new Date(d).getTime()) / 86400000)) : 0;

/** 界面上的日期：「12月15日」，不是今年的带上年份「2025年12月15日」。存储、排序、输入和导出仍用 YYYY-MM-DD */
export const dayText = (d?: string | null, now = today()): string => {
  const hit = /^(\d{4})-(\d{2})-(\d{2})/.exec(d || '');
  if (!hit) return d || '';
  return `${hit[1] === now.slice(0, 4) ? '' : `${hit[1]}年`}${Number(hit[2])}月${Number(hit[3])}日`;
};

/** 带时刻：「12月15日 14:38」 */
export const momentText = (at?: string | null, now = today()): string =>
  [dayText(at, now), /[T ](\d{2}:\d{2})/.exec(at || '')?.[1]].filter(Boolean).join(' ');

/** 秒级时间戳 → 本地的 YYYY-MM-DDTHH:MM，交给上面两个函数显示 */
export const localIso = (seconds: number): string =>
  new Date(seconds * 1000 - new Date(seconds * 1000).getTimezoneOffset() * 60000).toISOString().slice(0, 16);

export const fmtMonth = (m: string): string =>
  m ? `${Number(m.slice(0, 4))}年${Number(m.slice(5, 7))}月` : '日期未知';

// 运单运费显示：按填写币种——日元显示「X 円（≈¥Y）」，人民币只显示「¥Y」
export const shipFeeText = (currency: string | undefined, original: string | undefined, cny: string | number): string =>
  currency === 'JPY' && original ? `${fmtJPY(original)} 円（≈${yuan(cny)}）` : yuan(cny);
/** 运费方式的存储值里带点（旧账本也是），显示时换成全角空格。 */
export const shipMethod = (m: string) => m.replace(' · ', '　');
