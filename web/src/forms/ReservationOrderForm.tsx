// 预定的委托表单：一位客户的一次委托（约定日期、定金、备注）。
// 新委托时一并填要找的几张（专辑名、艺人、版本要求），「＋ 再加一张」逐行增加；从页头进来时先填客户称呼，
// 已有的客户可从候选里选，同名客户沿用（服务端 new_order 同口径）。编辑时只改委托本身，专辑在卡片上逐张改。
// 定金在这次委托第一次交付时抵扣；抵扣后定金不能再改。
import {useEffect, useRef, useState} from 'react';
import type {AppCtx} from '../state/AppContext';
import {reservationsOf, type ReserveOrder, type ReservePerson} from '../core/reservations';
import {Collapse} from '../components/ui/Collapse/Collapse';
import {Field, TextareaField} from './fields';
import {FormMessage, useFormFeedback} from './form-feedback';
import {useReserveSubmit} from './ReservationForms';

/** person 为空：页头「新委托」，先填称呼；order 有值：编辑这次委托 */
export function openOrderForm(app: AppCtx, person?: ReservePerson, order?: ReserveOrder) {
  app.openDrawer({title: order ? '编辑委托' : person ? `${person.name} · 新委托` : '新委托', asForm: true,
    content: <OrderForm person={person} order={order}/>});
}

interface Row {key: number; title: string; artist: string; requirement: string; leaving?: boolean}
const ROW_MS = 280;   // 与 --dur-slow 一致：行收起后再卸载

function OrderForm({person, order}: {person?: ReservePerson; order?: ReserveOrder}) {
  const {app, error, saving, act} = useReserveSubmit();
  const feedback = useFormFeedback();
  const names = reservationsOf(app.state.settings).people.map(p => p.name);
  const charged = !!order?.depositSaleId;
  const [v, setV] = useState({name: '', due: order?.due ?? '', deposit: order && Number(order.deposit) ? order.deposit : '', note: order?.note ?? ''});
  const nextKey = useRef(1);
  const [rows, setRows] = useState<Row[]>([{key: 0, title: '', artist: '', requirement: ''}]);
  const dirty = () => app.setDrawerDirty(true);
  const set = (patch: Partial<typeof v>) => { setV(prev => ({...prev, ...patch})); dirty(); };
  const setRow = (key: number, patch: Partial<Row>) => { setRows(rs => rs.map(r => r.key === key ? {...r, ...patch} : r)); dirty(); };
  const addRow = () => setRows(rs => [...rs, {key: nextKey.current++, title: '', artist: '', requirement: ''}]);
  const dropRow = (key: number) => {
    setRow(key, {leaving: true});
    setTimeout(() => setRows(rs => rs.filter(r => r.key !== key)), ROW_MS);
  };
  const live = rows.filter(r => !r.leaving);
  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    const meta = {due: v.due, deposit: v.deposit, note: v.note};
    if (order) return void act('save_order', {personId: person!.id, order: {id: order.id, ...meta}}, '委托已保存');
    const items = live.filter(r => r.title.trim() || r.artist.trim())
      .map(({title, artist, requirement}) => ({title, artist, requirement}));
    void act('new_order', {customer: person ? {id: person.id} : {name: v.name}, order: meta, items}, '已添加委托');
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
        <Field label="已收定金（选填，元）" name="reserve-deposit" inputMode="decimal" placeholder="0" value={v.deposit}
               disabled={charged} onChange={e => set({deposit: e.target.value})}/>
        <TextareaField label="备注" name="reserve-order-note" value={v.note} onChange={note => set({note})}/>
      </div>
      {!order ? <>
        <h3 className="section-title form-group-title">要找的专辑</h3>
        {rows.map((r, i) => <RowFields key={r.key} row={r} index={i} removable={live.length > 1}
          onChange={patch => setRow(r.key, patch)} onRemove={() => dropRow(r.key)}/>)}
        <button type="button" className="reserve-add-row" onClick={addRow}>＋ 再加一张</button>
      </> : null}
      <p className="reserve-hint">{charged ? '这次委托的定金已在交付时抵扣，不能再改。'
        : '定金在这次委托第一次交付时从应收里抵扣。'}</p>
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      {order && !delivered ? <button type="button" className="danger" disabled={saving} onClick={remove}>删除</button> : null}
      <button type="button" onClick={() => app.backDrawer()}>取消</button>
      <button type="submit" className="primary" aria-busy={saving} disabled={saving}>{order ? '保存' : '添加'}</button>
    </div>
  </form>;
}

/** 一行要找的专辑：挂载后下一帧展开，删除时先收起再卸载 */
function RowFields({row, index, removable, onChange, onRemove}: {
  row: Row; index: number; removable: boolean; onChange: (p: Partial<Row>) => void; onRemove: () => void;
}) {
  const [shown, setShown] = useState(index === 0);
  useEffect(() => { const id = requestAnimationFrame(() => setShown(true)); return () => cancelAnimationFrame(id); }, []);
  const n = `reserve-row-${row.key}`;
  return <Collapse open={shown && !row.leaving} className="reserve-row">
    <div className="reserve-row-head"><span>第 {index + 1} 张</span>
      {removable ? <button type="button" className="link-button" onClick={onRemove}>移除</button> : null}</div>
    <div className="form-grid">
      <Field label="专辑名" name={`${n}-title`} maxLength={200} value={row.title} onChange={e => onChange({title: e.target.value})}/>
      <Field label="艺人" name={`${n}-artist`} maxLength={200} value={row.artist} onChange={e => onChange({artist: e.target.value})}/>
      <Field label="版本要求（选填）" name={`${n}-req`} maxLength={200} placeholder="例如：初回限定、带侧标"
             value={row.requirement} onChange={e => onChange({requirement: e.target.value})}/>
    </div>
  </Collapse>;
}
