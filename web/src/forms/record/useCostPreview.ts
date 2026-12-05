// Purchase cost preview shares the quote lifecycle with shipment/sale forms.
import {yuan} from '../../core/format';
import {quoteText} from '../../core/rates';
import {useRate} from '../../core/use-rate';
import type {RecordValues} from './context';
import {paidOf} from '../../core/purchase';

export function useCostPreview(v: RecordValues, acquisition: boolean, actual = '') {
  const hidden = !acquisition || v.currency === 'CNY';
  const {rate, quote} = useRate(v.date, !hidden && v.price !== '' && actual === '');
  // 按实付（金额 + 买入运费 − 优惠）折算；登记过实际人民币支出时以它为准
  const paid = paidOf(v.price, v.buyPostage, v.coupon);
  const base = actual !== '' ? Number(actual) : rate === null || paid === null ? null : paid * rate / 100;
  const known = actual !== '' || v.price !== '';
  const cost = !known || base === null ? null : base + Number(v.fees || 0);
  let text = `折合成本 ${!known ? '—' : cost === null ? '待定' : yuan(Number(cost.toFixed(2)))}`;
  if (v.price !== '' && actual === '') text += ' · ' + quoteText(quote);
  return {hidden, text};
}
