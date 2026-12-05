// 预定单的两张表单：预定人（称呼、约定日期、定金、备注）与预定条目（专辑名、艺人、版本要求、备注）。
// 条目没有价格；已找到的条目在这里可以取消关联（回到待找），已交付的只能看。
// 保存走 /api/reservations，带当前版本号，两台设备同时改时提示刷新（同展示组）。
import {useState} from 'react';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import {reservationsOf, reserveAct, type Delivery, type ReserveItem, type ReservePerson} from '../core/reservations';
import {yuan} from '../core/format';
import {AlbumLine} from '../components/AlbumLine';
import {Field, TextareaField} from './fields';
import {FormMessage, useFormFeedback} from './form-feedback';
import {useFormSubmit} from './shared';
import '../pages/ReservationsPage.css';

export function openPersonForm(app: AppCtx, person?: ReservePerson) {
  app.openDrawer({title: person ? '编辑预定' : '添加预定', asForm: true, content: <PersonForm person={person}/>});
}

export function openItemForm(app: AppCtx, person: ReservePerson, item?: ReserveItem) {
  app.openDrawer({title: item ? '预定的专辑' : `${person.name} 要的专辑`, asForm: true,
    content: <ItemForm person={person} item={item}/>});
}

function useReserveSubmit() {
  const app = useApp();
  const {error, saving, run} = useFormSubmit();
  const act = (action: string, payload: Record<string, unknown>, msg: string) =>
    run(app, () => reserveAct(reservationsOf(app.state.settings).revision, action, payload), msg);
  return {app, error, saving, act};
}

function PersonForm({person}: {person?: ReservePerson}) {
  const {app, error, saving, act} = useReserveSubmit();
  const feedback = useFormFeedback();
  const [v, setV] = useState({name: person?.name ?? '', due: person?.due ?? '', deposit: person && Number(person.deposit) ? person.deposit : '', note: person?.note ?? ''});
  const set = (patch: Partial<typeof v>) => { setV(prev => ({...prev, ...patch})); app.setDrawerDirty(true); };
  const delivered = !!person && (person.items.some(i => i.status === 'delivered') || !!person.depositSaleId);
  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    void act('save_person', {person: {...(person ? {id: person.id} : {}), ...v}}, person ? '预定已保存' : '已添加预定');
  };
  const remove = () => {
    if (!person || !confirm(`删除「${person.name}」的预定？其中 ${person.items.length} 张专辑的记录一并删除，已入库的专辑不受影响。`)) return;
    void act('delete_person', {personId: person.id}, '预定已删除');
  };
  return <form id="reserve-person-form" onSubmit={submit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
    <div className="drawer-body">
      {feedback.feedback}
      <div className="form-grid">
        <Field label="称呼" name="reserve-name" required maxLength={60} placeholder="例如：小林" value={v.name}
               onChange={e => set({name: e.target.value})}/>
        <Field label="约定日期（选填）" name="reserve-due" type="date" value={v.due} onChange={e => set({due: e.target.value})}/>
        <Field label="已收定金（选填，元）" name="reserve-deposit" inputMode="decimal" placeholder="0" value={v.deposit}
               onChange={e => set({deposit: e.target.value})}/>
        <TextareaField label="备注" name="reserve-note" value={v.note} onChange={note => set({note})}/>
      </div>
      <p className="reserve-hint">定金在第一次交付时从应收里抵扣。</p>
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      {person && !delivered ? <button type="button" className="danger" disabled={saving} onClick={remove}>删除</button> : null}
      <button type="button" onClick={() => app.backDrawer()}>取消</button>
      <button type="submit" className="primary" aria-busy={saving} disabled={saving}>{person ? '保存' : '添加'}</button>
    </div>
  </form>;
}

function ItemForm({person, item}: {person: ReservePerson; item?: ReserveItem}) {
  const {app, error, saving, act} = useReserveSubmit();
  const feedback = useFormFeedback();
  const [v, setV] = useState({title: item?.title ?? '', artist: item?.artist ?? '', requirement: item?.requirement ?? '', note: item?.note ?? ''});
  const set = (patch: Partial<typeof v>) => { setV(prev => ({...prev, ...patch})); app.setDrawerDirty(true); };
  const rec = item?.recordId ? app.rec(item.recordId) : undefined;
  const locked = item?.status === 'delivered';
  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    void act('save_item', {personId: person.id, item: {...(item ? {id: item.id} : {}), ...v}}, item ? '已保存' : '已添加');
  };
  const only = (action: string, msg: string) => item && void act(action, {personId: person.id, itemId: item.id}, msg);
  return <form id="reserve-item-form" onSubmit={submit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
    <div className="drawer-body" inert={locked}>
      {feedback.feedback}
      {item && item.status !== 'wanted' ? <>
        <h3 className="section-title form-group-title">{locked ? '已交付' : '已找到'}</h3>
        {rec ? <AlbumLine r={rec} showCost={app.modules.acquisition}/> : <p className="reserve-hint">关联的专辑已不在库里</p>}
      </> : null}
      <div className="form-grid">
        <Field label="专辑名" name="reserve-title" maxLength={200} value={v.title} onChange={e => set({title: e.target.value})}/>
        <Field label="艺人" name="reserve-artist" maxLength={200} value={v.artist} onChange={e => set({artist: e.target.value})}/>
        <Field label="版本要求（选填）" name="reserve-req" maxLength={200} placeholder="例如：初回限定、带侧标"
               value={v.requirement} onChange={e => set({requirement: e.target.value})}/>
        <TextareaField label="备注" name="reserve-item-note" value={v.note} onChange={note => set({note})}/>
      </div>
      {!item ? <p className="reserve-hint">添加专辑时专辑名和艺人对上，会提示「{person.name}预定了这张」。</p> : null}
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      {item?.status === 'wanted' ? <button type="button" className="danger" disabled={saving}
        onClick={() => confirm('删除这条预定？') && only('delete_item', '已删除')}>删除</button> : null}
      {item?.status === 'found' ? <button type="button" disabled={saving}
        onClick={() => only('unlink', '已取消关联，回到待找')}>不是这张</button> : null}
      <button type="button" onClick={() => app.backDrawer()}>{locked ? '关闭' : '取消'}</button>
      {locked ? null : <button type="submit" className="primary" aria-busy={saving} disabled={saving}>{item ? '保存' : '添加'}</button>}
    </div>
  </form>;
}

/** 交付（记录售出）表单里的定金说明：首次交付从应收里抵扣定金，成交价仍按全价入账 */
export function DeliveryNote({delivery, gross}: {delivery: Delivery; gross: number | null}) {
  const deposit = Number(delivery.deposit);
  if (!deposit) return <p className="reserve-hint">渠道「私人」，交付后这些专辑在预定里记为已交付。</p>;
  const rest = gross === null ? null : Math.max(0, gross - deposit);
  return <p className="reserve-hint reserve-deposit">已收定金 <b>{yuan(deposit)}</b>
    {rest === null ? '，填好成交价后算出还需收多少' : <>，还需收 <b>{yuan(Number(rest.toFixed(2)))}</b></>}</p>;
}
