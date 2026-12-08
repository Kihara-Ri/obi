// 购买信息的金额行（与「记录售出」同一套 .row-group 行式布局）：买入金额（币种分段在右）、
// 买入运费、优惠（2026-12-05，与买入金额同币种，填了才显示实付）、买入日期、
// 额外费用（运单分摊注明）、折合成本。只返回行片段，外层 .row-group 由 RecordForm 提供，
// 购买渠道 / 入库位置作为同组的后续行。
import {Seg} from '../../components/ui/Seg';
import {Collapse} from '../../components/ui/Collapse';
import {useLatched} from '../../hooks/useLatched';
import {hasPurchaseExtras, paidOf} from '../../core/purchase';
import {fmtJPY, yuan} from '../../core/format';
import type {Currency, ShipmentItem} from '../../types';
import {AmountInput} from '../fields';
import type {FormCtx} from './context';

export function MoneySection({ctx, preview, shipItem}: {
  ctx: FormCtx; preview: {hidden: boolean; text: string}; shipItem?: ShipmentItem;
}) {
  const {v, set, dirty} = ctx;
  const jpy = v.currency === 'JPY';
  const unit = jpy ? '円' : '元';
  const round = (x: string) => x === '' ? x : String(Math.round(Number(x)));
  const paid = paidOf(v.price, v.buyPostage, v.coupon);
  const extras = hasPurchaseExtras(v.buyPostage, v.coupon);
  const paidText = useLatched(paid === null ? '实付待补（先填买入金额）'
    : paid < 0 ? '优惠超过了买入金额加运费'
      : `实付 ${jpy ? fmtJPY(paid) + ' 円' : yuan(Number(paid.toFixed(2)))}`, extras);
  const extraRow = (key: 'buyPostage' | 'coupon', label: string) => (
    <div className="row">
      <label htmlFor={`f-${key}`}>{label}</label>
      <div className="row-value">
        <AmountInput id={`f-${key}`} name={key} min="0" step={jpy ? 'any' : '0.01'}
                     inputMode={jpy ? 'numeric' : 'decimal'} integer={jpy}
                     value={v[key]} onValue={x => {set({[key]: x}); dirty();}}/>
        <span className="unit">{unit}</span>
      </div>
    </div>);
  return <>
    <div className="row amount-row">
      <label htmlFor="f-price">买入金额</label>
      <div className="row-value amount">
        {/* 日元不设步进限制：step 会把 1145 円这类非整十金额判为无效，编辑历史数据时保存被静默拦截 */}
        <AmountInput id="f-price" name="price" min="0"
               step={v.currency === 'JPY' ? 'any' : '0.01'}
               inputMode={v.currency === 'JPY' ? 'numeric' : 'decimal'}
               placeholder="必填，0 也可" value={v.price} integer={v.currency === 'JPY'} zeroOnEmpty={false}
               onValue={x => {set({price: x}); dirty();}}/>
        <Seg className="seg-cur" ariaLabel="币种"
             options={[{value: 'JPY', label: '円'}, {value: 'CNY', label: '元'}]}
             value={v.currency}
             onValue={c => set({
               currency: c as Currency,
               ...(c === 'JPY' ? {price: round(v.price), buyPostage: round(v.buyPostage), coupon: round(v.coupon)} : {}),
             })}/>
      </div>
    </div>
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
    <div className="row">
      <label htmlFor="f-fees">额外费用</label>
      <div className="row-value">
        <AmountInput id="f-fees" name="fees" min="0" step="0.01" inputMode="decimal"
                     value={v.fees} onValue={x => {set({fees: x}); dirty();}}/>
        <span className="unit">元</span>
      </div>
    </div>
    {shipItem?.feeOriginal
      ? <p className="row-note">含国际运费 {fmtJPY(shipItem.feeOriginal)} 円 ≈ {yuan(shipItem.fee)}</p> : null}
    {!preview.hidden ? <p className="row-note">{preview.text}</p> : null}
  </>;
}
