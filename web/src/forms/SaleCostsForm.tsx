// 销售单费用编辑：售出中与已交易共用，始终按原售出币种填写。
// 2026-12-03：合单可逐张改成交价（旧单的平均价在这里改正）；平台扣费、寄出运费、打包费整单共享、按张数平摊。
// 闲鱼同步登记的订单成交价以订单为准，只改费用。
import {useState} from 'react';
import {api} from '../core/api';
import {shipFeeText, sum, yuan} from '../core/format';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import type {Currency, Sale} from '../types';
import {AmountInput} from './fields';
import {AlbumLine} from '../components/AlbumLine';
import {FormMessage, useFormFeedback} from './form-feedback';
import {useFormSubmit, useRate} from './shared';
import {SalePrices} from './SalePrices';
import {isPrivateChannel} from '../core/channels';
import type {Prices} from './SalePrices';

export function openSaleCostsForm(app: AppCtx, sale: Sale) {
  app.openDrawer({title: '修改销售费用', asForm: true, content: <SaleCostsForm sale={sale}/>});
}

const FEES = [['fees', '平台扣费合计'], ['postage', '寄出运费'], ['packing', '打包费']] as const;
type FeeKey = typeof FEES[number][0];

function SaleCostsForm({sale}: {sale: Sale}) {
  const app = useApp();
  const {error, saving, run} = useFormSubmit();
  const feedback = useFormFeedback();
  const jpy = sale.currency === 'JPY';
  const currency: Currency = jpy ? 'JPY' : 'CNY';
  // 日元只接受整数：库里存的是两位小数格式（108.00），编辑界面取整回显
  const shown = (orig: string | undefined, cny: string | undefined) => {
    const v = jpy ? orig : cny;
    return v == null || v === '' ? '0' : jpy ? String(Math.round(Number(v))) : v;
  };
  const initialFees = Object.fromEntries(FEES.map(([k]) =>
    [k, shown(sale[`${k}Original` as const], sale[k])])) as Record<FeeKey, string>;
  const [fees, setFees] = useState(initialFees);
  const [prices, setPrices] = useState<Prices>(() => Object.fromEntries(sale.items.map(i =>
    [i.recordId, shown(i.grossOriginal, i.gross)])));
  const editPrices = sale.items.length > 1 && !sale.xianyuOrder;
  const pricesChanged = sale.items.some(i => Number(prices[i.recordId]) !== Number(shown(i.grossOriginal, i.gross)));
  const changed = pricesChanged || FEES.some(([k]) => Number(fees[k]) !== Number(initialFees[k]));
  const rateInfo = useRate(sale.date, jpy && changed && !sale.rateQuote);
  const rate = sale.rateQuote?.rate ? Number(sale.rateQuote.rate) : rateInfo.rate;
  const rs = sale.items.map(i => app.rec(i.recordId)).filter(r => !!r);
  const unknown = sale.items.some(i => i.profit === null);
  // 没改的沿用库里的人民币金额（不按今天汇率重算），改了的日元按售出日汇率折算
  const convert = (value: string, was: string, cny: string | undefined) => {
    if (value === '') return null;
    if (Number(value) === Number(was)) return Number(cny || 0);
    return jpy ? rate === null ? null : Number(value) * rate / 100 : Number(value);
  };
  const parts = [
    ...sale.items.map(i => convert(prices[i.recordId] ?? '', shown(i.grossOriginal, i.gross), i.gross)),
    ...FEES.map(([k]) => { const c = convert(fees[k], initialFees[k], sale[k]); return c === null ? null : -c; }),
  ];
  const net = parts.includes(null) ? null : parts.reduce<number>((n, x) => n + x!, 0);
  const shipping = sale.status === 'shipping';
  // 私人渠道没有平台扣费：扣费为 0 时不显示这一项（旧单若记过扣费仍可改）
  const priv = isPrivateChannel(sale.channel);
  const unit = jpy ? '日元' : '元';
  const onFee = (k: FeeKey) => (v: string) => { setFees(f => ({...f, [k]: v})); app.setDrawerDirty(true); };
  const onPrice = (id: string, v: string) => { setPrices(p => ({...p, [id]: v})); app.setDrawerDirty(true); };
  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    run(app, () => api('sale-update', {id: sale.id, ...fees, ...(editPrices ? {prices} : {})}), '销售费用已更新');
  };
  return <form onSubmit={submit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
    <div className="drawer-body">
      {feedback.feedback}
      {editPrices ? <SalePrices rs={rs} prices={prices} currency={currency}
                                showCost={app.modules.acquisition} onPrice={onPrice}/>
        : rs.map(r => <AlbumLine key={r.id} r={r} showCost={app.modules.acquisition}/>)}
      <p className="small-note">{sale.date} 售出 · {sale.channel} · 成交{editPrices ? '合计' : '价'} {shipFeeText(sale.currency, sale.grossOriginal, sale.gross)}</p>
      <div className="form-grid form-section">
        {FEES.filter(([k]) => !(k === 'fees' && priv && !Number(fees.fees))).map(([k, label]) => (
          <div className="field" key={k}>
            <label htmlFor={`f-sale-${k}`}>{`${label}（${unit}）`}</label>
            <AmountInput id={`f-sale-${k}`} name={`sale-${k}`} required min="0" step={jpy ? 'any' : '0.01'}
              inputMode={jpy ? 'numeric' : 'decimal'} integer={jpy} value={fees[k]} onValue={onFee(k)}/>
          </div>
        ))}
      </div>
      {priv ? null : <p className="small-note">平台有多项服务费时填写合计；确认收货后仍可补录、修改。</p>}
      {jpy ? <p className="small-note">按售出日汇率折算人民币。</p> : null}
      <div className="preview sale-preview">
        <div className="line"><b>{yuan(net)}</b><span>{shipping ? '预计到手' : '到手'}</span>
          {app.modules.acquisition && net !== null && !unknown ? <>
            <span className="hint">· {shipping ? '预估利润' : '利润'}</span>
            <span>{yuan(net - sum(rs, 'cost'))}</span>
          </> : null}
          {app.modules.acquisition && unknown ? <span className="hint">· 成本待补</span> : null}
        </div>
        {net === null && jpy ? <p>暂无售出日汇率，无法预览折算金额。</p> : null}
        {rs.length > 1 ? <p>扣费、运费、打包费按张数平摊，到手与利润自动更新。</p> : null}
      </div>
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      <button type="button" onClick={() => app.backDrawer()}>取消</button>
      <button type="submit" className="primary" aria-busy={saving} disabled={saving}>保存费用</button>
    </div>
  </form>;
}
