// 编辑在途包裹：改运输方式 / 运费 / 打包费 / 日期 / 备注，并可移出或添加专辑（总运费与打包费不变、按新张数重新平摊）。
import {useEffect, useRef, useState} from 'react';
import {api} from '../core/api';
import {yuan} from '../core/format';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import type {Currency} from '../types';
import {Field, MoneyField, TextareaField} from './fields';
import {Dropdown} from '../components/ui/Dropdown';
import {AlbumLine} from '../components/AlbumLine';
import {FormMessage, useFormFeedback} from './form-feedback';
import {useFormSubmit, useRate} from './shared';
import {methodOptions, costLineText, PackingField, roundFor, shipCny} from './shipShared';

export function openShipmentEdit(app: AppCtx, id: string) {
  app.openDrawer({title: '编辑包裹', asForm: true, content: <ShipmentEditForm id={id}/>});
}

function ShipmentEditForm({id}: {id: string}) {
  const app = useApp();
  const s = app.state.shipments.find(x => x.id === id);
  const {error, saving, run} = useFormSubmit();
  const feedback = useFormFeedback();
  const [v, setV] = useState(() => s ? {
      method: s.method, date: s.date,
      currency: (s.currency || 'CNY') as Currency,
      cost: s.currency === 'JPY' && s.costOriginal ? String(Math.round(Number(s.costOriginal))) : s.cost,
      packing: s.currency === 'JPY' ? String(Math.round(Number(s.packingOriginal || 0))) : s.packing || '0',
      note: s.note,
    }
    : {method: '', date: '', currency: 'CNY' as Currency, cost: '', packing: '0', note: ''});
  // 增减专辑：移出的包内专辑 id、新加入的海外库存 id；总运费不变，按新张数重新平摊
  const [removed, setRemoved] = useState<string[]>([]);
  const [added, setAdded] = useState<string[]>([]);
  const [picking, setPicking] = useState(false);
  const set = (patch: Partial<typeof v>) => { setV(prev => ({...prev, ...patch})); app.setDrawerDirty(true); };
  const toggle = (list: string[], setList: (l: string[]) => void, rid: string) =>
    setList(list.includes(rid) ? list.filter(x => x !== rid) : [...list, rid]);
  // 与打开时快照比对：没改动或改回原值时按钮置灰
  const pristine = useRef(JSON.stringify(v));
  const itemsEdited = removed.length > 0 || added.length > 0;
  const edited = JSON.stringify(v) !== pristine.current || itemsEdited;
  useEffect(() => { app.setDrawerDirty(edited); }, [edited]);
  const o0 = JSON.parse(pristine.current) as typeof v;
  const moneyEdited = v.cost !== o0.cost || v.packing !== o0.packing || v.currency !== o0.currency;
  const repricing = moneyEdited || v.currency === 'JPY' && v.date !== o0.date;
  const rateInfo = useRate(v.date, v.currency === 'JPY' && repricing && (Number(v.cost) !== 0 || Number(v.packing) !== 0));
  const basis = repricing ? rateInfo.quote : s?.rateQuote;
  const rate = basis?.rate == null ? null : Number(basis.rate);
  const cny = shipCny(v.currency, v.cost, rate);
  const packCny = shipCny(v.currency, v.packing || '0', rate);
  if (!s) return null;

  const transit = s.status === 'transit';
  const inPack = s.items.map(i => app.rec(i.recordId)).filter((r): r is NonNullable<typeof r> => !!r);
  const candidates = app.state.records.filter(r => r.status === 'overseas');
  const count = s.items.length - removed.length + added.length;
  const stored = Number(s.cost) + Number(s.packing || 0);
  const total = !repricing ? stored : cny === null || packCny === null ? null : cny + packCny;
  const before = stored / s.items.length;
  const after = total === null || count === 0 ? null : total / count;

  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    // 只在运费、打包费或币种改过时带上三者（一起按同一币种重算）；仅增减专辑时沿用原总额，不按当日汇率重算
    const money = moneyEdited ? {cost: v.cost, packing: v.packing || '0', currency: v.currency} : {};
    run(app, () => api('shipment-update', {id, method: v.method, date: v.date, note: v.note, ...money,
      ...(removed.length ? {remove: removed} : {}), ...(added.length ? {add: added} : {})}));
  };

  return (
    <form id="ship-edit-form" onSubmit={submit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
      <div className="drawer-body">
        {feedback.feedback}
        <div className="field">
          <span className="field-label"><label>运输方式</label></span>
          <Dropdown id="edit-method" label="运输方式" value={v.method}
                    options={methodOptions(v.method)} onPick={m => set({method: m})}/>
        </div>
        <section className="money-block form-section">
          <div className="money-row">
            <MoneyField label="运费" name="edit-cost" currency={v.currency} value={v.cost}
                        onCurrency={(c, val) => set({currency: c, cost: val, packing: roundFor(c, v.packing)})}
                        onChange={val => set({cost: val})}/>
            <Field label="发货日期" name="edit-date" type="date" required value={v.date}
                   onChange={e => set({date: e.target.value})}/>
          </div>
          {v.currency === 'JPY' && <div className="cost-line">{!repricing && !basis ? `已记录折合成本 ${yuan(s.cost)}` : costLineText(v.currency, v.cost, rate, cny, basis)}</div>}
          <PackingField name="edit-packing" currency={v.currency} value={v.packing} onChange={val => set({packing: val})}/>
        </section>
        <TextareaField label="备注" name="edit-note" value={v.note} onChange={val => set({note: val})}/>
        <section className="form-section ship-items">
          <div className="field-label"><label>包内专辑 · {count} 张</label></div>
          {inPack.map(r => (
            <div key={r.id} className={'ship-item' + (removed.includes(r.id) ? ' removed' : '')}>
              <AlbumLine r={r} showCost={false}/>
              {transit && <button type="button" className="ghost" aria-label={removed.includes(r.id) ? `保留 ${r.title}` : `移出 ${r.title}`}
                                  onClick={() => toggle(removed, setRemoved, r.id)}>{removed.includes(r.id) ? '保留' : '移出'}</button>}
            </div>
          ))}
          {added.map(rid => app.rec(rid)).filter((r): r is NonNullable<typeof r> => !!r).map(r => (
            <div key={r.id} className="ship-item added">
              <AlbumLine r={r} showCost={false}/>
              <button type="button" className="ghost" aria-label={`取消添加 ${r.title}`}
                      onClick={() => toggle(added, setAdded, r.id)}>取消</button>
            </div>
          ))}
          {transit && <button type="button" className="ghost ship-add" aria-expanded={picking}
                              onClick={() => setPicking(p => !p)}>{picking ? '收起' : '＋ 添加专辑'}</button>}
          {transit && picking && (candidates.length === 0 ? <p className="small-note">海外库存里没有可加入的专辑。</p>
            : candidates.map(r => (
              <label key={r.id} className="ship-item pick">
                <input type="checkbox" checked={added.includes(r.id)} onChange={() => toggle(added, setAdded, r.id)}/>
                <AlbumLine r={r} showCost={false}/>
              </label>
            )))}
          {!transit && <p className="small-note">已签收的包裹不能增减专辑；需要时先回滚签收。</p>}
        </section>
        <p className="small-note">
          {itemsEdited && after !== null
            ? `${repricing ? '重算运费后' : '运费与打包费总额不变，重新平摊'}：每张 ${yuan(Number(before.toFixed(2)))} → ${yuan(Number(after.toFixed(2)))}，保存后各张成本随之调整。`
            : `修改运费、打包费或日元发货日期会重算成本分摊（当前每张 ${yuan(Number(before.toFixed(2)))}）。`}
        </p>
      </div>
      <div className="drawer-footer">
        <FormMessage error={error}/>
        <button type="button" onClick={() => app.backDrawer()}>取消</button>
        <button type="submit" className="primary" aria-busy={saving} disabled={saving || !edited || count === 0}>保存修改</button>
      </div>
    </form>
  );
}
