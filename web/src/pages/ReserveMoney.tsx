// 委托的三格金额：应收 / 定金已收 / 毛利和利润率（只算还没交付的），下面一行尾款和没算进去的张数。
// 用在「全部」总览卡、每位客户的摘要卡和单个客户卡。一张价格都还没有时整块不显示。
// showProfit 跟随「购入记录」模块：没开就没有成本，只留应收和定金。
import {percent, yuanShort, type ReserveTotals} from '../core/reserve-profit';
import './ReserveMoney.css';

export function ReserveMoney({totals: t, showProfit, total = false}: {totals: ReserveTotals; showProfit: boolean; total?: boolean}) {
  const note = [t.balance > 0 ? `尾款 ${yuanShort(t.balance)}` : '',
    t.unpriced ? `${t.unpriced} 张未定价` : '',
    showProfit && t.unknownCost ? `${t.unknownCost} 张成本未定，没算进毛利` : ''].filter(Boolean).join('　');
  const cell = (label: string, value: string, tone = '') => <div><dt>{label}</dt><dd className={tone}>{value}</dd></div>;
  return <>
    <dl className={`reserve-totals${showProfit ? '' : ' is-two'}`}>
      {cell(total ? '预计应收' : '应收', yuanShort(t.receivable))}
      {cell('定金已收', yuanShort(t.deposit))}
      {showProfit ? cell(total ? '预计毛利' : '毛利和利润率',
        t.counted ? `${yuanShort(t.profit)}${t.profitPrice > 0 ? `　${percent(t.profit / t.profitPrice)}` : ''}` : '—',
        t.counted ? (t.profit < 0 ? 'negative' : 'positive') : '') : null}
    </dl>
    {note ? <p className="reserve-money">{note}</p> : null}
  </>;
}
