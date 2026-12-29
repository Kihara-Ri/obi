// 批量采购以最小货币单位平摊整单费用，尾差按录入顺序分配，原始单价不变。
import type {Currency, Status} from '../types';

export type BatchCommon = {currency: Currency; date: string; location: string; status: Status; order: string;
  postage: string; coupon: string; fees: string};
export type BatchRow = Record<string, unknown>;

export function minor(value: string, currency: Currency): number {
  const m = /^(\d+)(?:\.(\d{1,2}))?$/.exec(value.trim() || '0');
  if (!m || currency === 'JPY' && /[1-9]/.test(m[2] || '')) throw new Error('请输入有效金额（日元为整数）');
  const n = Number(m[1]) * (currency === 'JPY' ? 1 : 100) + (currency === 'JPY' ? 0 : Number((m[2] ?? '').padEnd(2,'0')));
  if (!Number.isSafeInteger(n) || n > 1_000_000_000_000) throw new Error('金额过大');
  return n;
}
export function moneyMinor(n: number, currency: Currency): string {
  return currency === 'JPY' ? String(n) : String(Math.floor(n / 100)) + '.' + String(n % 100).padStart(2, '0');
}
export function allocateBatch(value: string, count: number, currency: Currency): string[] {
  if (!Number.isInteger(count) || count < 1 || count > 500) throw new Error('请选择 1–500 张唱片');
  const n = minor(value, currency);
  return Array.from({length: count}, (_, i) => moneyMinor(Math.floor(n / count) + (i < n % count ? 1 : 0), currency));
}
export function batchBody(rows: BatchRow[], shared: BatchCommon) {
  const {currency, date, location, status, order} = shared;
  if (!date || !location.trim()) throw new Error('请填写整单购买日期和渠道');
  if (!rows.length) throw new Error('请先添加专辑');
  const ids = rows.map(r => r.purchaseDraft).filter(Boolean);
  if (new Set(ids).size !== ids.length) throw new Error('同一张草稿不能重复入账');
  const shares = [allocateBatch(shared.postage, rows.length, currency), allocateBatch(shared.coupon, rows.length, currency),
    allocateBatch(shared.fees, rows.length, 'CNY')];
  const items = rows.map((row, i) => {
    if (row.currency !== currency || row.price === '' || row.price == null) throw new Error('请核对每张唱片的单价与币种');
    const t = (key: string) => String(row[key] ?? '0');
    const postage = minor(t('buyPostage'), currency) + minor(shares[0][i], currency);
    const coupon = minor(t('coupon'), currency) + minor(shares[1][i], currency);
    const fees = minor(t('fees'), 'CNY') + minor(shares[2][i], 'CNY');
    if (minor(t('price'), currency) + postage < coupon) throw new Error('某张优惠超过单价加运费，请调整整单优惠');
    const note = [String(row.note ?? ''), order.trim() ? '订单号：' + order.trim() : ''].filter(Boolean).join('\n');
    return {...row, currency, date, location: location.trim(), status, note, actual:'', price:t('price'),
      buyPostage: moneyMinor(postage, currency), coupon:moneyMinor(coupon,currency), fees:moneyMinor(fees,'CNY')};
  });
  return {items};
}
