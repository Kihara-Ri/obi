// 预定的委托表单：一位客户的一次委托（约定日期、备注、每张定金）。
// 新委托时一并选要找的几张：按专辑名 / 艺人搜出专辑点选（只确认专辑，版本买到后扫条码定），搜不到再手动填；
// 每张可填定金，价格没定的先空着。编辑委托时逐张列出定金（OrderDeposits），交付过的只读。
// 从页头进来时先填客户称呼，已有的客户可从候选里选，同名客户沿用（服务端 new_order 同口径）。
// 编辑时只改委托本身；给已有委托加专辑走 openAddAlbumsForm（服务端 add_items）。
// 旧版「整次委托一笔定金」只在还有金额时显示，第一次交付时抵扣，抵扣后不能再改；分到每张后可清空。
import {useState} from 'react';
import type {AppCtx} from '../state/AppContext';
import {ME, reservationsOf, type ReserveOrder, type ReservePerson} from '../core/reservations';
import {Field, TextareaField} from './fields';
import {FormMessage, useFormFeedback} from './form-feedback';
import {useReserveSubmit} from './ReservationForms';
import {AlbumsField, draftItems, emptyDraft, type AlbumsDraft} from './ReserveAlbums';
import {OrderDeposits} from './ReserveDeposit';
import {BellIco} from '../components/icons';

/** person 为空：页头「新委托」，先填称呼；order 有值：编辑这次委托 */
export function openOrderForm(app: AppCtx, person?: ReservePerson, order?: ReserveOrder) {
  app.openDrawer({title: order ? '编辑委托' : person ? `${person.name} · 新委托` : '新委托', asForm: true,
    content: <OrderForm person={person} order={order}/>});
}

/** 给已有委托添加要找的专辑 */
export function openAddAlbumsForm(app: AppCtx, person: ReservePerson, order: ReserveOrder) {
  app.openDrawer({title: person.id === ME ? '添加想要的专辑' : `${person.name} 要的专辑`, asForm: true, content: <AddAlbumsForm person={person} order={order}/>});
}

function OrderForm({person, order}: {person?: ReservePerson; order?: ReserveOrder}) {
  const {app, error, saving, act} = useReserveSubmit();
  const feedback = useFormFeedback();
  const names = reservationsOf(app.state.settings).people.map(p => p.name);
  const charged = !!order?.depositSaleId;
  const [v, setV] = useState({name: '', due: order?.due ?? '', deposit: order && Number(order.deposit) ? order.deposit : '', note: order?.note ?? ''});
  const legacy = !!order && (charged || Number(order.deposit) > 0);   // 旧版整次定金
  const [deposits, setDeposits] = useState<Record<string, string>>(() =>
    Object.fromEntries((order?.items ?? []).map(i => [i.id, i.deposit ?? ''])));
  const [albums, setAlbums] = useState<AlbumsDraft>(emptyDraft);
  const set = (patch: Partial<typeof v>) => { setV(prev => ({...prev, ...patch})); app.setDrawerDirty(true); };
  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    const meta = {due: v.due, deposit: legacy ? v.deposit : '', note: v.note};
    if (order) return void act('save_order', {personId: person!.id, order: {id: order.id, ...meta, deposits}}, '委托已保存');
    void act('new_order', {customer: person ? {id: person.id} : {name: v.name}, order: meta, items: draftItems(albums)}, '已添加委托');
  };
  const remove = () => {
    if (!order || !person || !confirm(`删除这次委托？其中 ${order.items.length} 张专辑的记录一并删除，已入库的专辑不受影响。`)) return;
    void act('delete_order', {personId: person.id, orderId: order.id}, '委托已删除');
  };
  const delivered = charged || !!order?.items.some(i => i.status === 'delivered');
  return <form id="reserve-order-form" onSubmit={submit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
    <div className="drawer-body">
      {feedback.feedback}
      <div className="form-grid">
        {!person ? <>
          <Field label="客户" name="reserve-name" required maxLength={60} placeholder="例如：小林" list="reserve-names"
                 autoComplete="off" value={v.name} onChange={e => set({name: e.target.value})}/>
          <datalist id="reserve-names">{names.map(n => <option key={n} value={n}/>)}</datalist>
        </> : null}
        <Field label="约定日期（选填）" name="reserve-due" type="date" value={v.due} onChange={e => set({due: e.target.value})}/>
        {legacy ? <Field exchange={charged ? undefined : deposit => set({deposit})} label="整次定金（旧）" name="reserve-deposit" inputMode="decimal" placeholder="0" value={v.deposit}
               disabled={charged} onChange={e => set({deposit: e.target.value})}/> : null}
        <TextareaField label="备注" name="reserve-order-note" value={v.note} onChange={note => set({note})}/>
      </div>
      {legacy ? <p className="reserve-hint">{charged ? '已在交付时抵扣' : '旧版整次定金：分到每张后清空'}</p> : null}
      {order ? <OrderDeposits items={order.items} values={deposits} legacy={legacy ? Number(v.deposit) || 0 : 0}
        onChange={(id, val) => { setDeposits(d => ({...d, [id]: val})); app.setDrawerDirty(true); }}/>
        : <AlbumsField withDeposit value={albums} onChange={d => { setAlbums(d); app.setDrawerDirty(true); }}/>}
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      {order && !delivered ? <button type="button" className="danger" disabled={saving} onClick={remove}>删除</button> : null}
      <button type="button" onClick={() => app.backDrawer()}>取消</button>
      <button type="submit" className="primary" aria-busy={saving} disabled={saving}>{order ? '保存' : '添加'}</button>
    </div>
  </form>;
}

function AddAlbumsForm({person, order}: {person: ReservePerson; order: ReserveOrder}) {
  const {app, error, saving, act} = useReserveSubmit();
  const feedback = useFormFeedback();
  const [albums, setAlbums] = useState<AlbumsDraft>(emptyDraft);
  const items = draftItems(albums);
  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    void act('add_items', {personId: person.id, orderId: order.id, items}, `已添加 ${items.length} 张`);
  };
  return <form id="reserve-add-form" onSubmit={submit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
    <div className="drawer-body">
      {feedback.feedback}
      <AlbumsField withDeposit={person.id !== ME} value={albums} onChange={d => { setAlbums(d); app.setDrawerDirty(true); }}/>
      <p className="reserve-note">{BellIco}<span>入库对上时提醒</span>
        <b className="reserve-badge">{person.id === ME ? '在想要清单里' : `${person.name}预定了这张`}</b></p>
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      <button type="button" onClick={() => app.backDrawer()}>取消</button>
      <button type="submit" className="primary" aria-busy={saving} disabled={saving || !items.length}>
        {items.length ? `添加 ${items.length} 张` : '添加'}</button>
    </div>
  </form>;
}
