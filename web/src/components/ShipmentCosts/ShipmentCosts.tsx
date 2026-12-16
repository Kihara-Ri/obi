// ShipmentCosts：包裹头部的金额区（2026-12-16）。运费、打包费、每张分摊并排成格；
// 每格是小标签 + 粗体主金额，日元包裹在主金额后附「≈¥」折合，三格放不下时折合换到下一行。
// 每张分摊取服务器逐张明细，各张不一致（分摊尾差）时取出现最多的一档，标签写「每张约」。
import {useAmountTransition} from '../../hooks/useAmountTransition';
import type {Shipment} from '../../types';
import {fmtJPY, yuan} from '../../core/format';
import './ShipmentCosts.css';

export interface AmountLines {main: string; converted?: string}

const lines = (currency: string | undefined, original: string | null | undefined, cny: string | null | undefined): AmountLines =>
  currency === 'JPY' && original ? {main: `${fmtJPY(original)} 円`, converted: cny === null ? '待折算' : `≈${yuan(cny)}`} : {main: yuan(cny ?? original)};

// 每张分摊 = 运费份额 + 打包费份额（旧包裹没有打包费）
const add = (a?: string | null, b?: string | null) => a == null ? a : (Number(a) + Number(b || 0)).toFixed(2);

export function perCopyShare(s: Shipment): {lines: AmountLines; approximate: boolean} | null {
  if (!s.items.length) return null;
  const mixed = (Number(s.packingOriginal ?? s.packing) && s.packingCurrency && s.packingCurrency !== s.currency)
    || (Number(s.dutyOriginal ?? s.duty) && s.dutyCurrency !== s.currency);
  const all = s.items.map(i => mixed && s.ratePending ? {main:'待折算'} : lines(mixed ? 'CNY' : s.currency,
    add(add(i.feeOriginal, i.packingOriginal), i.dutyOriginal), add(add(i.fee, i.packing), i.duty)));
  const counts = new Map<string, number>();
  for (const l of all) counts.set(JSON.stringify(l), (counts.get(JSON.stringify(l)) || 0) + 1);
  const top = [...counts.entries()].reduce((a, b) => b[1] > a[1] ? b : a);
  return {lines: JSON.parse(top[0]) as AmountLines, approximate: counts.size > 1};
}

function Cell({label, amount}: {label: string; amount: AmountLines}) {
  return <div className="ship-cost" role="group" aria-label={`${label} ${amount.main}${amount.converted ? `，${amount.converted}` : ''}`}>
    <span className="ship-cost-label">{label}</span>
    <span className="ship-cost-value">
      <b key={amount.main}>{amount.main}</b>
      {amount.converted ? <small key={amount.converted}>{amount.converted}</small> : null}
    </span>
  </div>;
}

export function ShipmentCosts({s}: {s: Shipment}) {
  const amounts = useAmountTransition<HTMLDivElement>(JSON.stringify([s.ratePending,s.cost,s.packing,s.duty,s.items.length]));
  const packed = Number(s.packing ?? s.packingOriginal ?? 0) !== 0;
  const per = perCopyShare(s);
  const taxed = !!Number(s.dutyOriginal ?? s.duty);
  const cells = 1 + Number(taxed) + (packed ? 1 : 0) + (per ? 1 : 0);
  return <div ref={amounts} className="ship-costs" data-cells={cells}>
    <Cell label="运费" amount={lines(s.currency, s.costOriginal, s.cost)}/>
    {packed ? <Cell label="打包" amount={lines(s.packingCurrency ?? s.currency, s.packingOriginal, s.packing)}/> : null}
    {taxed ? <Cell label="关税" amount={lines(s.dutyCurrency, s.dutyOriginal, s.duty)}/> : null}
    {per ? <Cell label={per.approximate ? '每张约' : '每张'} amount={per.lines}/> : null}
  </div>;
}
