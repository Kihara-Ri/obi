// 购买信息的金额行（与「记录售出」同一套 .row-group 行式布局）：买入金额（币种分段在右）、
// 买入运费、优惠（2026-12-05，与买入金额同币种，填了才显示实付）、买入日期、
// 额外费用（运单分摊注明）、折合成本。只返回行片段，外层 .row-group 由 RecordForm 提供，
// 购买渠道 / 入库位置作为同组的后续行。
import {Collapse} from '../../components/ui/Collapse';
import {useLatched} from '../../hooks/useLatched';
import {hasPurchaseExtras, paidOf} from '../../core/purchase';
import {fmtJPY, yuan} from '../../core/format';
import type {ShipmentItem} from '../../types';
import {MoneyRow} from '../fields';
import type {FormCtx} from './context';

export function MoneySection({ctx, preview, shipItem}: {
  ctx: FormCtx; preview: {hidden: boolean; text: string}; shipItem?: ShipmentItem;
}) {
  const {v, set, dirty} = ctx;
  const jpy = v.currency === 'JPY';
  const round = (x: string) => x === '' ? x : String(Math.round(Number(x)));
  const paid = paidOf(v.price, v.buyPostage, v.coupon);
  const extras = hasPurchaseExtras(v.buyPostage, v.coupon);
  const paidText = useLatched(paid === null ? '实付待补（先填买入金额）'
    : paid < 0 ? '优惠超过了买入金额加运费'
      : `实付 ${jpy ? fmtJPY(paid) + ' 円' : yuan(Number(paid.toFixed(2)))}`, extras);
  const extraRow = (key: 'buyPostage' | 'coupon', label: string) => (
    <MoneyRow label={label} exchange={v.currency} day={v.date} id={`f-${key}`} name={key} min="0"
      step={jpy ? 'any' : '0.01'} inputMode={jpy ? 'numeric' : 'decimal'} integer={jpy}
      value={v[key]} onValue={x => {set({[key]: x}); dirty();}}/>);
  return <>
    <MoneyRow label="买入金额" id="f-price" name="price" min="0" step={jpy ? 'any' : '0.01'}
      inputMode={jpy ? 'numeric' : 'decimal'} placeholder="必填，0 也可"
      value={v.price} integer={jpy} zeroOnEmpty={false} onValue={x => {set({price: x}); dirty();}}
      currency={v.currency} onCurrency={currency => set({currency,
        ...(currency === 'JPY' ? {price: round(v.price), buyPostage: round(v.buyPostage), coupon: round(v.coupon)} : {}),
      })}/>
    {extraRow('buyPostage', '买入运费')}
    {extraRow('coupon', '优惠')}
    <Collapse open={extras}><p className={`row-note${paid !== null && paid < 0 ? ' negative' : ''}`}>{paidText}</p></Collapse>
    <div className="row">
      <label htmlFor="f-date">买入日期</label>
      <div className="row-value">
        <input id="f-date" name="date" type="date" value={v.date}
               onChange={e => { set({date: e.target.value}); dirty(); }}/>
      </div>
    </div>
    <MoneyRow label="额外费用" exchange="CNY" day={v.date} id="f-fees" name="fees" min="0"
      step="0.01" inputMode="decimal" value={v.fees} onValue={x => {set({fees: x}); dirty();}}/>
    {shipItem?.feeOriginal
      ? <p className="row-note">含国际运费 {fmtJPY(shipItem.feeOriginal)} 円 ≈ {yuan(shipItem.fee)}</p> : null}
    {!preview.hidden ? <p className="row-note">{preview.text}</p> : null}
  </>;
}
