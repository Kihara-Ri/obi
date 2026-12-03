// 打包 / 编辑包裹两个表单共用：日本邮政运输方式清单、日元运费折算提示行与打包费输入。
import {yuan} from '../core/format';
import {AmountInput} from './fields';
import {quoteText} from '../core/rates';
import type {RateQuote, Currency} from '../types';

// 日本邮政个人国际邮件全方案（官网服务一览，按速度从快到慢）：
// EMS / 国际航空信函 / 小型包装物（航空·SAL·船运）/ 国际小包（航空·SAL·船运）。
// SAL 经济航空现全面停运，标注保留备查。
export const JP_METHODS: {value: string; label: string}[] = [
  {value: 'EMS', label: 'EMS'},
  {value: '国际航空信函', label: '国际航空信函（エアパケット）'},
  {value: '小型包装物 · 航空', label: '小型包装物 · 航空'},
  {value: '小型包装物 · SAL', label: '小型包装物 · SAL（停运）'},
  {value: '小型包装物 · 船运', label: '小型包装物 · 船运'},
  {value: '国际小包 · 航空', label: '国际小包 · 航空'},
  {value: '国际小包 · SAL', label: '国际小包 · SAL（停运）'},
  {value: '国际小包 · 船运', label: '国际小包 · 船运'},
];

// 历史运单可能是列表外的旧值（如「国际小包」「航空件」），编辑时追加为可选项保留显示
export const methodOptions = (cur: string) => {
  const os = JP_METHODS.slice();
  if (cur && !os.some(o => o.value === cur)) os.push({value: cur, label: cur});
  return os;
};

// 日元运费的折算提示行（与买入金额的「折合成本」口径一致）
export const costLineText = (currency: Currency, cost: string, rate: number | null, cny: number | null, quote?: RateQuote | null) => {
  if (currency !== 'JPY') return '';
  let text = `折合成本 ${cost === '' ? '—' : cny === null ? '待定' : yuan(Number(cny.toFixed(2)))}`;
  if (cost !== '' && cny === null) text += ' · ' + quoteText(quote ?? null);
  if (rate !== null) text += ` · ${quote ? quoteText(quote) : `100 円 = ¥${Number(rate).toFixed(2)}`}`;
  return text;
};


// 运输金额折人民币（预览用；入账以服务端折算为准）：空 → null，日元缺汇率 → null
export const shipCny = (currency: Currency, value: string, rate: number | null): number | null =>
  value === '' ? null : Number(value) === 0 ? 0 : currency === 'CNY' ? Number(value)
    : rate === null ? null : Number(value) * rate / 100;

// 打包费（2026-12-03）：与运费同币种（币种由运费行的分段决定），按张数平摊进成本
export function PackingField({name, currency, value, onChange}: {
  name: string; currency: Currency; value: string; onChange: (v: string) => void;
}) {
  const jpy = currency === 'JPY';
  return (
    <div className="field packing-field">
      <label htmlFor={`f-${name}`}>打包费（{jpy ? '日元' : '人民币'}）</label>
      <AmountInput id={`f-${name}`} name={name} min="0" step={jpy ? 'any' : '0.01'}
                   inputMode={jpy ? 'numeric' : 'decimal'} integer={jpy} placeholder="0"
                   value={value} onValue={onChange}/>
    </div>
  );
}

// 切到日元时打包费取整（运费由 MoneyField 自己取整）
export const roundFor = (currency: Currency, value: string) =>
  currency === 'JPY' && value !== '' ? String(Math.round(Number(value))) : value;
