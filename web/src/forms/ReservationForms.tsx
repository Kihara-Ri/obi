// 预定的客户表单（称呼、备注）与已有专辑条目的表单（专辑名、艺人、版本要求、定金、备注），以及交付表单里的定金说明。
// 委托（约定日期、定金）与选要找的专辑（专辑搜索 / 手动）在 ReservationOrderForm.tsx。
// 条目表单：头部一张专辑只出现一次（ReserveItemHead），下面是行式分组（label 左、值右）；条目没有价格；已找到的条目在这里可以取消关联（回到待找），已交付的只能看。
// 点圆圈先记为找到、还没入库的，头部下面一张「扫码入库」卡片：库里有同名的先列出来选，否则打开添加专辑扫条码，保存后关联上。
// 保存走 /api/reservations，带当前版本号，两台设备同时改时提示刷新（同展示组）。
import {useState} from 'react';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import {ME, itemLabel, itemsOf, reservationsOf, reserveAct, type Delivery, type ReserveItem, type ReserveOrder, type ReservePerson} from '../core/reservations';
import {yuan} from '../core/format';
import {AmountInput, Field, TextareaField} from './fields';
import {FormMessage, useFormFeedback} from './form-feedback';
import {useFormSubmit} from './shared';
import {ReserveItemHead} from './ReserveItemHead';
import {openFound} from './ReserveFound';
import {BarcodeIco} from '../components/icons';
import '../pages/ReservationsPage.css';
import './ReserveFound.css';

export function openPersonForm(app: AppCtx, person: ReservePerson) {
  app.openDrawer({title: '编辑客户', asForm: true, content: <PersonForm person={person}/>});
}

export function openItemForm(app: AppCtx, person: ReservePerson, order: ReserveOrder, item: ReserveItem) {
  app.openDrawer({title: person.id === ME ? '想要的专辑' : '预定的专辑', asForm: true,
    content: <ItemForm person={person} order={order} item={item}/>});
}

export function useReserveSubmit() {
  const app = useApp();
  const {error, saving, run} = useFormSubmit();
  const act = (action: string, payload: Record<string, unknown>, msg: string) =>
    run(app, () => reserveAct(reservationsOf(app.state.settings).revision, action, payload), msg);
  return {app, error, saving, act};
}

function PersonForm({person}: {person: ReservePerson}) {
  const {app, error, saving, act} = useReserveSubmit();
  const feedback = useFormFeedback();
  const [v, setV] = useState({name: person.name, note: person.note});
  const set = (patch: Partial<typeof v>) => { setV(prev => ({...prev, ...patch})); app.setDrawerDirty(true); };
  const items = itemsOf(person);
  const delivered = person.orders.some(o => o.depositSaleId) || items.some(i => i.status === 'delivered');
  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    void act('save_person', {person: {id: person.id, ...v}}, '已保存');
  };
  const remove = () => {
    if (!confirm(`删除客户「${person.name}」？${person.orders.length} 次委托、${items.length} 张专辑的记录一并删除，已入库的专辑不受影响。`)) return;
    void act('delete_person', {personId: person.id}, '客户已删除');
  };
  return <form id="reserve-person-form" onSubmit={submit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
    <div className="drawer-body">
      {feedback.feedback}
      <div className="form-grid">
        <Field label="称呼" name="reserve-name" required maxLength={60} value={v.name}
               onChange={e => set({name: e.target.value})}/>
        <TextareaField label="备注" name="reserve-note" value={v.note} onChange={note => set({note})}/>
      </div>
      {delivered ? <p className="reserve-hint">这位客户已有交付记录，不能删除。</p> : null}
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      {!delivered ? <button type="button" className="danger" disabled={saving} onClick={remove}>删除</button> : null}
      <button type="button" onClick={() => app.backDrawer()}>取消</button>
      <button type="submit" className="primary" aria-busy={saving} disabled={saving}>保存</button>
    </div>
  </form>;
}

function ItemForm({person, order, item}: {person: ReservePerson; order: ReserveOrder; item: ReserveItem}) {
  const {app, error, saving, act} = useReserveSubmit();
  const feedback = useFormFeedback();
  const mine = person.id === ME;
  const [v, setV] = useState({title: item.title, artist: item.artist, requirement: item.requirement, note: item.note, deposit: item.deposit ?? ''});
  const set = (patch: Partial<typeof v>) => { setV(prev => ({...prev, ...patch})); app.setDrawerDirty(true); };
  const rec = item.recordId ? app.rec(item.recordId) : undefined;
  const locked = item.status === 'delivered';
  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    const {deposit, ...rest} = v;
    void act('save_item', {personId: person.id, orderId: order.id, item: {id: item.id, ...rest, ...(mine ? {} : {deposit})}}, '已保存');
  };
  const textRow = (key: 'title' | 'artist' | 'requirement', label: string, placeholder: string) => <div className="row">
    <label htmlFor={`ri-${key}`}>{label}</label>
    <div className="row-value"><input id={`ri-${key}`} name={`reserve-${key}`} maxLength={200} placeholder={placeholder}
                                      value={v[key]} onChange={e => set({[key]: e.target.value})}/></div>
  </div>;
  const only = (action: string, msg: string) => void act(action, {personId: person.id, itemId: item.id}, msg);
  return <form id="reserve-item-form" onSubmit={submit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
    <div className="drawer-body" inert={locked}>
      {feedback.feedback}
      <ReserveItemHead item={item} rec={rec} mine={mine} showCost={app.modules.acquisition}/>
      {item.status !== 'wanted' && item.recordId && !rec ? <p className="reserve-hint">关联的专辑已不在库里</p> : null}
      {item.status === 'found' && !item.recordId ? <div className="reserve-unlinked-card">
        <span><b>{mine ? '已入手' : '已找到'}，还没入库</b><small>到手后扫条码定版本，保存后就关联上</small></span>
        <button type="button" className="primary" onClick={() => openFound(app, {personId: person.id, itemId: item.id, name: mine ? '我' : person.name,
          label: itemLabel(item), title: item.title, artist: item.artist}, item)}>{BarcodeIco}扫码入库</button>
      </div> : null}
      <div className="row-group reserve-item-rows">
        {!item.recordId && item.status !== 'delivered' ? <>
          {textRow('title', '专辑名', '')}
          {textRow('artist', '艺人', '')}
        </> : null}
        {textRow('requirement', '版本要求', '选填，如初回限定')}
        {!mine ? <div className="row">
          <label htmlFor="ri-deposit">{locked ? '定金 · 已抵扣' : '定金'}</label>
          <div className="row-value">
            <AmountInput id="ri-deposit" name="reserve-item-deposit" min="0" step="0.01" inputMode="decimal" placeholder="未定"
                         zeroOnEmpty={false} value={v.deposit} onValue={deposit => set({deposit})}/>
            <span className="unit">元</span>
          </div>
        </div> : null}
        <div className="row reserve-note-row">
          <label htmlFor="ri-note">备注</label>
          <div className="row-value">
            <textarea id="ri-note" name="reserve-item-note" rows={1} placeholder="选填" maxLength={2000}
                      value={v.note} onChange={e => set({note: e.target.value})}/>
          </div>
        </div>
      </div>
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      {item.status === 'wanted' ? <button type="button" className="danger" disabled={saving}
        onClick={() => confirm(person.id === ME ? '从想要清单里删除这张？' : '删除这条预定？') && only('delete_item', '已删除')}>删除</button> : null}
      {item.status === 'found' ? <button type="button" disabled={saving}
        onClick={() => only('unlink', item.recordId ? '已取消关联，回到待找' : '已回到待找')}>{item.recordId ? '不是这张' : '还没找到'}</button> : null}
      <button type="button" onClick={() => app.backDrawer()}>{locked ? '关闭' : '取消'}</button>
      {locked ? null : <button type="submit" className="primary" aria-busy={saving} disabled={saving}>保存</button>}
    </div>
  </form>;
}

/** 交付（记录售出）表单里的定金说明：从应收里抵扣这几张的定金（及旧版整次定金），成交价仍按全价入账 */
export function DeliveryNote({delivery, gross}: {delivery: Delivery; gross: number | null}) {
  const deposit = Number(delivery.deposit);
  if (!deposit) return <p className="reserve-hint">渠道「私人」，交付后这些专辑在预定里记为已交付。</p>;
  const rest = gross === null ? null : Math.max(0, gross - deposit);
  return <p className="reserve-hint reserve-deposit">已收定金 <b>{yuan(deposit)}</b>
    {rest === null ? '，填好成交价后算出还需收多少' : <>，还需收 <b>{yuan(Number(rest.toFixed(2)))}</b></>}</p>;
}
