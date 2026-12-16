// 打包 / 编辑包裹两个表单共用：日本邮政运输方式清单、日元运费折算提示行与费用行组。
import {useAmountTransition} from '../hooks/useAmountTransition';
import {yuan} from '../core/format';
import {MoneyRow, DateChipsRow} from './fields';
import {Dropdown} from '../components/ui/Dropdown';
import {Collapse} from '../components/ui/Collapse';
import {useLatched} from '../hooks/useLatched';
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
  if (quote?.status === 'future') return '先记日元，发货日汇率公布后自动折算';
  let text = `折合成本 ${cost === '' ? '—' : cny === null ? '待定' : yuan(Number(cny.toFixed(2)))}`;
  if (cost !== '' && cny === null) text += ' · ' + quoteText(quote ?? null);
  if (rate !== null) text += ` · ${quote ? quoteText(quote) : `100 円 = ¥${Number(rate).toFixed(2)}`}`;
  return text;
};


// 运输金额折人民币（预览用；入账以服务端折算为准）：空 → null，日元缺汇率 → null
export const shipCny = (currency: Currency, value: string, rate: number | null): number | null =>
  value === '' ? null : Number(value) === 0 ? 0 : currency === 'CNY' ? Number(value)
    : rate === null ? null : Number(value) * rate / 100;

// 旧包裹沿用运费币种，新包裹关税默认人民币。
export interface ShipMoney {
  method: string; date: string; currency: Currency; cost: string; packing: string;
  packingCurrency: Currency; duty: string; dutyCurrency: Currency;
}
export const needsRate = (v: ShipMoney) => v.currency === 'JPY' && !!Number(v.cost)
  || v.packingCurrency === 'JPY' && !!Number(v.packing) || v.dutyCurrency === 'JPY' && !!Number(v.duty);

export function ShipMoneyRows({prefix, v, set}: {
  prefix: string; v: ShipMoney; set: (patch: Partial<ShipMoney>) => void;
}) {
  return (
    <div className="row-group ship-rows">
      <div className="row">
        <label>运输方式</label>
        <div className="row-value">
          <Dropdown id={`${prefix}-method`} label="运输方式" value={v.method}
                    options={methodOptions(v.method)} onPick={m => set({method: m})}/>
        </div>
      </div>
      <DateChipsRow label="发货日期" value={v.date} onChange={d => set({date: d})}/>
      {([['cost', 'currency', '运费'], ['packing', 'packingCurrency', '打包费'], ['duty', 'dutyCurrency', '关税']] as const)
        .map(([key, unit, label]) => {
          const yen = v[unit] === 'JPY';
          return <MoneyRow key={key} label={label} id={`f-${prefix}-${key}`} name={`${prefix}-${key}`}
            min="0" step={yen ? 'any' : '0.01'} required={key === 'cost'} zeroOnEmpty={key !== 'cost'}
            inputMode={yen ? 'numeric' : 'decimal'} integer={yen} placeholder={yen || key !== 'cost' ? '0' : '0.00'}
            value={v[key]} onValue={x => set({[key]: x})} currency={v[unit]}
            onCurrency={c => set({[unit]: c, [key]: roundFor(c, v[key])})}/>;
        })}
    </div>
  );
}

// 切到日元时运费、打包费取整
export const roundFor = (currency: Currency, value: string) =>
  currency === 'JPY' && value !== '' ? String(Math.round(Number(value))) : value;

// 打包运输默认日元（日本邮政按日元收费），记住上次所选
export const SHIP_CURRENCY_PREF = 'shipCurrency';

// 日元折算提示行：切到人民币时随高度收起（收起期间保留上一次的文字），切回日元时展开
export function ShipCostLine({show, text, pending}: {show: boolean; text: string; pending: boolean}) {
  const shown = useLatched(text, show);
  const line = useAmountTransition<HTMLDivElement>(pending ? 'pending' : 'amount');
  return <Collapse open={show}><div className="cost-line" ref={line}>{shown}</div></Collapse>;
}
