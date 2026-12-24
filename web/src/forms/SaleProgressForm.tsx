// 售出单进度的三个表单：定金与发货（改条款）、收到尾款、发货（可合并发出）。入口在 pages/SaleCard。
import {useState} from 'react';
import type {FormEvent, ReactNode} from 'react';
import {api} from '../core/api';
import {today, yuan} from '../core/format';
import {reservationsOf} from '../core/reservations';
import {customerOf, depositOf, owedOf, shipMates} from '../core/sale-progress';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import type {Sale} from '../types';
import {AlbumLine} from '../components/AlbumLine';
import {Collapse} from '../components/ui/Collapse';
import {DateChipsRow, MoneyRow} from './fields';
import {FormMessage, useFormFeedback} from './form-feedback';
import {SaleProgressRows} from './SaleProgressRows';
import type {SaleProgressValue} from './SaleProgressRows';
import {defaultMates, ShipMates} from './ShipMates';
import {useFormSubmit} from './shared';

const open = (title: string, Body: (p: {sale: Sale}) => ReactNode) => (app: AppCtx, sale: Sale) =>
  app.openDrawer({title, asForm: true, compact: true, content: <Body sale={sale}/>});

export const openSaleTermsForm = open('定金与发货', TermsForm);
export const openBalanceForm = open('收到尾款', BalanceForm);
export const openShipForm = open('发货', ShipForm);

function Shell({sale, submit, label, children}: {sale: Sale; submit: () => Promise<unknown>; label: string; children: ReactNode}) {
  const app = useApp();
  const {error, saving, run} = useFormSubmit();
  const feedback = useFormFeedback();
  const onSubmit = (e: FormEvent) => { e.preventDefault(); void run(app, submit); };
  return <form onSubmit={onSubmit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
    <div className="drawer-body">
      {feedback.feedback}
      {sale.items.map(i => app.rec(i.recordId)).filter(r => !!r).map(r => <AlbumLine key={r.id} r={r}/>)}
      {children}
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      <button type="button" onClick={() => app.backDrawer()}>取消</button>
      <button type="submit" className="primary" aria-busy={saving} disabled={saving}>{label}</button>
    </div>
  </form>;
}

function TermsForm({sale: s}: {sale: Sale}) {
  const app = useApp();
  const [v, setV] = useState<SaleProgressValue>({awaitingShip: !!s.awaitingShip, shippedDate: s.shippedDate || (s.awaitingShip ? '' : s.date),
    deposit: s.deposit ?? '', due: s.due ?? '', balancePaid: s.balancePaid ?? '', buyer: s.buyer?.personId ?? ''});
  const set = (patch: Partial<SaleProgressValue>) => { setV(p => ({...p, ...patch})); app.setDrawerDirty(true); };
  const fixed = !!s.reservation;
  const {deposit, buyer, shippedDate, ...rest} = v;
  // 旧单没有发货日期：没改动就不替它补一个
  const shipped = v.awaitingShip || (!s.awaitingShip && !s.shippedDate && shippedDate === s.date) ? {} : {shippedDate};
  const submit = () => api('sale-action', {id: s.id, action: 'terms', ...rest, ...shipped, ...(fixed ? {} : {deposit, buyer})});
  return <Shell sale={s} submit={submit} label="保存">
    <div className="row-group">
      <SaleProgressRows value={v} onValue={set} day={s.date} people={reservationsOf(app.state.settings).people}
                        fixed={fixed} cny={s.currency !== 'JPY'} showShipped/>
      {s.balancePaid ? <div className="row">
        <label htmlFor="f-balance-paid">尾款已收</label>
        <div className="row-value"><input id="f-balance-paid" type="checkbox" checked={!!v.balancePaid}
          onChange={e => set({balancePaid: e.target.checked ? s.balancePaid! : ''})}/></div>
      </div> : null}
    </div>
  </Shell>;
}

function BalanceForm({sale: s}: {sale: Sale}) {
  const [date, setDate] = useState(today());
  return <Shell sale={s} submit={() => api('sale-action', {id: s.id, action: 'pay_balance', date})} label="收到尾款">
    <div className="preview sale-preview">
      <div className="line"><b>{yuan(owedOf(s))}</b><span>尾款</span></div>
      <p>成交 {yuan(s.gross)} − 已收定金 {yuan(depositOf(s))}</p>
    </div>
    <div className="row-group"><DateChipsRow label="收款日期" value={date} onChange={setDate}/></div>
  </Shell>;
}

function ShipForm({sale: s}: {sale: Sale}) {
  const app = useApp();
  const mates = shipMates(app.state.sales, customerOf(s)?.personId, s.id);
  const [chosen, setChosen] = useState(() => defaultMates(mates));
  const [date, setDate] = useState(today());
  const all = [s, ...mates.filter(m => chosen.includes(m.id))];
  const cny = all.every(x => x.currency !== 'JPY');
  const total = (xs: Sale[]) => String(Number(xs.reduce((n, x) => n + Number(x.postage || 0), 0).toFixed(2)));
  const [typed, setTyped] = useState<string | null>(null);   // 没改过就跟着勾选的单合计
  const postage = typed ?? total(all);
  const toggle = (id: string) => { setChosen(c => c.includes(id) ? c.filter(x => x !== id) : [...c, id]); app.setDrawerDirty(true); };
  const submit = () => api('sale-action', {action: 'ship', ids: all.map(x => x.id), date, ...(cny && typed !== null ? {postage: typed || '0'} : {})});
  return <Shell sale={s} submit={submit} label={all.length > 1 ? `一起发出 ${all.length} 笔` : '发货'}>
    {mates.length ? <ShipMates sales={mates} chosen={chosen} onToggle={toggle}/> : null}
    <div className="row-group">
      <DateChipsRow label="发货日期" value={date} onChange={setDate}/>
      <Collapse className="row-collapse" open={cny}>
        <MoneyRow label={all.length > 1 ? '整包运费' : '寄出运费'} exchange="CNY" day={date} id="f-ship-postage" name="postage" min="0" step="0.01"
                  inputMode="decimal" placeholder="0" value={postage} onValue={x => { setTyped(x); app.setDrawerDirty(true); }}/>
      </Collapse>
    </div>
  </Shell>;
}
