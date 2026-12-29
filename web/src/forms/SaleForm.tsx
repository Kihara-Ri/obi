import {quoteText} from '../core/rates';
// 记录售出 / 合单售出表单：分组列表行（手机友好，label 左、值右）+ 实时预览到手
// 与预估利润。合单时每张各填成交价（SalePrices），平台扣费、寄出运费、打包费整单共享、
// 按张数平摊（2026-12-03）。日期用「今天/昨天/选日期」快捷块，渠道用历史渠道块；
// 日本平台渠道（メルカリ等）自动切日元，按售出日汇率折算人民币入账（同运费口径）。
import {useState} from 'react';
import {api} from '../core/api';
import {prefs} from '../core/prefs';
import {sum, today, yuan} from '../core/format';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import type {Currency} from '../types';
import {MoneyRow, DateChipsRow, Field, TextareaField} from './fields';
import {CurrencySeg} from './ExchangeInput';
import {AlbumLine} from '../components/AlbumLine';
import {FormMessage, useFormFeedback} from './form-feedback';
import {useFormSubmit, useRate} from './shared';
import {Details} from '../components/ui/Details';
import {Collapse} from '../components/ui/Collapse';
import {isPrivateChannel, PRIVATE_CHANNEL} from '../core/channels';
import {priceTotal, roundPrices, SalePrices} from './SalePrices';
import type {Prices} from './SalePrices';
import type {Delivery} from '../core/reservations';
import {deliveryFor, reservationsOf} from '../core/reservations';
import {postageShare, shipMates} from '../core/sale-progress';
import {DeliveryNote} from './ReservationForms';
import {emptyProgress, newSaleProgress, SaleProgressRows} from './SaleProgressRows';
import {defaultMates, ShipMates} from './ShipMates';

// 点这些渠道自动切日元；遇到新的日本平台就往这里加
const JP_CHANNELS = new Set(['メルカリ']);
// 整单共享的费用：合单时按张数平摊到每张。私人渠道没有平台，不显示平台扣费（按 0 提交）
const SHARED_FEES = [['fees', '平台扣费合计'], ['postage', '寄出运费'], ['packing', '打包费']] as const;

/** delivery：预定交付，渠道固定「私人」，买家带入称呼，首次交付显示定金抵扣；不传时按预定自动判断 */
export function openSaleForm(app: AppCtx, ids: string[], delivery: Delivery | undefined = deliveryFor(reservationsOf(app.state.settings), ids)) {
  const rs = ids.map(app.rec).filter(Boolean);
  app.openDrawer({title: delivery ? `交付给 ${delivery.name}` : rs.length > 1 ? '合单售出' : '记录售出',
    asForm: true, content: <SaleForm ids={ids} delivery={delivery}/>});
}

// 历史售出渠道按频次排序，取前 6（与购买渠道 ShopField 同一套归并思路）
function saleChannels(channels: string[]): string[] {
  const freq = new Map<string, number>();
  channels.forEach(c => { if (c) freq.set(c, (freq.get(c) || 0) + 1); });
  return [...freq.keys()].sort((a, b) => freq.get(b)! - freq.get(a)! || a.localeCompare(b, 'zh')).slice(0, 6);
}

function SaleForm({ids, delivery}: {ids: string[]; delivery?: Delivery}) {
  const app = useApp();
  const {error, saving, run} = useFormSubmit();
  const feedback = useFormFeedback();
  const savedChannel = delivery ? PRIVATE_CHANNEL : prefs.get('saleChannel', '闲鱼');
  const [v, setV] = useState({
    prices: Object.fromEntries(ids.map(id => [id, ''])) as Prices,
    date: today(), fees: '0', postage: '0', packing: '0',
    channel: savedChannel, address: delivery?.name ?? '',
    orderId: '', note: '',
    currency: (JP_CHANNELS.has(savedChannel) ? 'JPY' : 'CNY') as Currency,
  });
  const [customChannel, setCustomChannel] = useState(false);
  // 还没发货的单可记定金、尾款日与归属客户；委托交付时可带上这位客户其余待发的一起发出（2026-12-24）
  const [progress, setProgress] = useState(emptyProgress);
  const mates = shipMates(app.state.sales, delivery?.personId);
  const [chosen, setChosen] = useState(() => defaultMates(mates));
  const priv = isPrivateChannel(v.channel);
  const set = (patch: Partial<typeof v>) => { setV(prev => ({...prev, ...patch})); app.setDrawerDirty(true); };
  // 切日元时金额取整（与买入金额/运费的币种切换同款）
  const round = (x: string) => x === '' ? '' : String(Math.round(Number(x)));
  const switchCurrency = (c: Currency) => set(c === 'JPY' ? {
    currency: c, prices: roundPrices(v.prices),
    fees: round(v.fees), postage: round(v.postage), packing: round(v.packing),
  } : {currency: c});
  const setPrice = (id: string, x: string) => set({prices: {...v.prices, [id]: x}});
  const rs = ids.map(app.rec).filter((r): r is NonNullable<typeof r> => !!r);
  const multi = ids.length > 1;
  const total = priceTotal(v.prices, ids);
  const gross = total === null ? '' : String(total);
  // 合并发出时整包运费按张数分，这里只算自己那一份
  const together = v.currency === 'CNY' && !progress.awaitingShip ? mates.filter(m => chosen.includes(m.id)) : [];
  const shared = [priv ? '0' : v.fees, postageShare(v.postage, rs.length, together), v.packing];
  const unknown = rs.some(r => r.cost === null);
  const csum = sum(rs, 'cost');
  const rateInfo = useRate(v.date, v.currency === 'JPY' && [...Object.values(v.prices), ...shared].some(x => Number(x || 0) !== 0));
  const rate = rateInfo.rate;
  const toCny = (x: string): number | null =>
    Number(x || 0) === 0 ? 0 : v.currency === 'CNY' ? Number(x) : rate === null ? null : Number(x) * Number(rate) / 100;
  const gc = gross === '' ? null : toCny(gross);
  const costs = shared.map(x => toCny(x || '0'));
  const net = gc === null || costs.includes(null) ? null : costs.reduce<number>((n, x) => n - x!, gc);

  const hist = saleChannels(app.state.sales.map(s => s.channel)).filter(c => !isPrivateChannel(c));
  // 「私人」固定排在最后，不占历史渠道的名额
  // 上次用过的渠道和当前输入的渠道即使不在历史里也留在列表中，切到别的渠道时不会消失
  const extra = [...new Set([savedChannel, v.channel].filter(c => c && !hist.includes(c) && !isPrivateChannel(c)))];
  const channels = [...extra, ...hist, PRIVATE_CHANNEL];
  const profit = net === null ? null : Number((net - csum).toFixed(2));
  const zero = [gross, ...shared].every(x => Number(x || 0) === 0);
  const curLine = gross === '' ? '—' : zero ? '折合 ¥0.00' : rate === null
    ? quoteText(rateInfo.quote)
    : gc === null ? quoteText(rateInfo.quote)
      : `折合 ${yuan(Number(gc.toFixed(2)))} · ${quoteText(rateInfo.quote)}`;

  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    run(app, async () => {
      if (!delivery) prefs.set('saleChannel', v.channel);
      await api('sales', {...v, ...(priv ? {fees: '0'} : {}), ids, ...(delivery ? {reservation: delivery.personId} : {}), ...newSaleProgress(progress, together.map(m => m.id), !!delivery, v.currency === 'CNY')});   // prices 逐件成交价，服务端合计为成交总价
    });
  };

  // 日元金额不设步进限制：成交价/扣费/运费常是非整十数（如 108 円＝成交价 10%）
  const step = v.currency === 'JPY' ? 'any' : '0.01';

  return (
    <form id="sale-form" onSubmit={submit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
      <div className="drawer-body">
        {feedback.feedback}
        {multi ? <SalePrices day={v.date} rs={rs} prices={v.prices} currency={v.currency}
                             showCost={app.modules.acquisition} onPrice={setPrice}/>
          : rs.map(r => <AlbumLine key={r.id} r={r} showCost={app.modules.acquisition}/>)}
        <div className="row-group">
          {multi ? <div className="row amount-row">
            <label>成交合计</label>
            <div className="row-value amount">
              <output className="sale-total">{gross === '' ? '—' : gross}</output>
              <CurrencySeg value={v.currency} onValue={switchCurrency}/>
            </div>
          </div> : <MoneyRow label="成交价" id="f-gross" name="gross" required min="0" step={step}
            inputMode={v.currency === 'JPY' ? 'numeric' : 'decimal'} placeholder={v.currency === 'JPY' ? '0' : '0.00'}
            value={v.prices[ids[0]] ?? ''} zeroOnEmpty={false} onValue={x => setPrice(ids[0], x)}
            currency={v.currency} onCurrency={switchCurrency}/>}
          <DateChipsRow label="售出日期" value={v.date} onChange={d => set({date: d})}/>
          {SHARED_FEES.map(([key, label]) => {
            const row = <MoneyRow key={key} label={label} exchange={v.currency} day={v.date}
              id={`f-${key}`} name={key} min="0" step={step} inputMode={v.currency === 'JPY' ? 'numeric' : 'decimal'}
              disabled={key === 'fees' && priv} placeholder="0" value={v[key]} integer={v.currency === 'JPY'}
              onValue={x => set({[key]: x})}/>;
            return key === 'fees' ? <Collapse key={key} className="row-collapse" open={!priv}>{row}</Collapse> : row;
          })}
          <SaleProgressRows value={progress} day={v.date} people={reservationsOf(app.state.settings).people}
            fixed={!!delivery} cny={v.currency === 'CNY'}
            onValue={patch => { setProgress(p => ({...p, ...patch})); app.setDrawerDirty(true); }}/>
          {delivery ? null : <><div className="row">
            <label>渠道</label>
            <div className="row-value chips">
              {channels.map(c => (
                <button type="button" key={c} className={`chip${v.channel === c && !customChannel ? ' on' : ''}`}
                        onClick={() => { set({channel: c, currency: JP_CHANNELS.has(c) ? 'JPY' : 'CNY'}); setCustomChannel(false); }}>{c}</button>
              ))}
              <button type="button" className={`chip${customChannel ? ' on' : ''}`} aria-label="自定义渠道"
                      onClick={() => setCustomChannel(x => !x)}>＋</button>
            </div>
          </div>
          <Collapse className="row-collapse" open={customChannel}>
            <div className="row">
              <label htmlFor="f-channel">自定义</label>
              <div className="row-value">
                <input id="f-channel" name="channel" placeholder="输入渠道名称" value={v.channel}
                       onChange={e => set({channel: e.target.value,
                         ...(JP_CHANNELS.has(e.target.value.trim()) ? {currency: 'JPY' as Currency} : {})})}/>
              </div>
            </div>
          </Collapse></>}
        </div>
        {mates.length ? <Collapse open={!progress.awaitingShip && v.currency === 'CNY'}>
          <ShipMates sales={mates} chosen={chosen} onToggle={id => setChosen(c => c.includes(id) ? c.filter(x => x !== id) : [...c, id])}/>
        </Collapse> : null}
        {delivery ? <DeliveryNote delivery={delivery} gross={gc}/> : null}
        {v.currency === 'JPY' ? <div className="cost-line">{curLine}</div> : null}
        <div className="preview sale-preview">
          <div className="line">
            <b>{net === null ? '—' : yuan(net)}</b><span>预计到手</span>
            {app.modules.acquisition && net !== null && !unknown ? <>
              <span className="hint">· 预估利润</span>
              <span className={profit! < 0 ? 'negative' : 'positive'}>{yuan(profit)}</span>
            </> : null}
            {app.modules.acquisition && unknown ? <span className="hint">· 成本待补，利润稍后自动补齐</span> : null}
            {multi ? <span className="hint">· 扣费、运费、打包费按张数平摊</span> : null}
          </div>
          <p>买家签收、钱款到账后点「确认收货」转为已售出；{priv ? '运费' : '平台扣费和运费'}之后仍可修改。</p>
        </div>
        <Details className="adv" summary="更多信息">
          <div className="form-grid">
            <Field label={priv ? '买家（选填）' : '买家地址（选填）'} name="address"
                   placeholder={priv ? '称呼，方便以后查找' : '用于后续数据分析'}
                   value={v.address} onChange={e => set({address: e.target.value})}/>
            <Field label="订单号" name="orderId" value={v.orderId} onChange={e => set({orderId: e.target.value})}/>
            <TextareaField label="备注" name="sale-note" value={v.note} onChange={val => set({note: val})}/>
          </div>
        </Details>
      </div>
      <div className="drawer-footer">
        <FormMessage error={error}/>
        <button type="button" onClick={() => app.backDrawer()}>取消</button>
        <button type="submit" className="primary" aria-busy={saving} disabled={saving}>确认售出</button>
      </div>
    </form>
  );
}
