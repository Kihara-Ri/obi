// 买入实付（2026-12-05）：买入金额 + 买入运费 − 优惠，与买入金额同一币种。
// 旧记录没有运费 / 优惠字段，按 0；买入金额待补时实付也待补（null）。
export function paidOf(price: string | undefined, postage?: string, coupon?: string): number | null {
  if (price === '' || price == null) return null;
  return Number(price) + Number(postage || 0) - Number(coupon || 0);
}

/** 是否填了买入运费或优惠（有才单独列出实付） */
export const hasPurchaseExtras = (postage?: string, coupon?: string): boolean =>
  !!Number(postage || 0) || !!Number(coupon || 0);
