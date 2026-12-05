// 预定页（「更多 › 记录 › 预定」）：一位客户一张卡，客户长期保留，时不时来一次新委托。
// 有进行中委托的客户在前（最近的约定日期在前），没有的排后。页头「新委托」先填称呼，同名客户沿用。
// 增删条目、找到、交付后条目与委托按 useListFlip 平滑重排，新条目淡入、删掉的原地淡出。
import {useRef} from 'react';
import {useApp} from '../state/AppContext';
import {PageHead} from '../components/PageHead';
import {itemsOf, orderOpen, reservationsOf, type ReservePerson} from '../core/reservations';
import {openOrderForm} from '../forms/ReservationOrderForm';
import {ReservationCard} from './ReservationCard';
import {useListFlip} from './useListFlip';
import './ReservationsPage.css';

const active = (p: ReservePerson) => p.orders.some(orderOpen);
const nextDue = (p: ReservePerson) => p.orders.filter(orderOpen).map(o => o.due || '9999').sort()[0] ?? '9999';

export function ReservationsPage() {
  const app = useApp();
  const doc = reservationsOf(app.state.settings);
  const people = [...doc.people].sort((a, b) => Number(active(b)) - Number(active(a))
    || nextDue(a).localeCompare(nextDue(b)) || a.createdAt.localeCompare(b.createdAt));
  const items = doc.people.flatMap(itemsOf);
  const wanted = items.filter(i => i.status === 'wanted').length;
  const found = items.filter(i => i.status === 'found').length;
  const pageRef = useRef<HTMLDivElement>(null);
  useListFlip(pageRef, people.map(p => `${p.id}:${p.orders.map(o => o.id + ':' + o.items.map(i => i.id + i.status).join('.')).join('|')}`).join(','),
    'reserve', {selector: '.reserve-item[data-id]'});
  return <div className="reserve-page" ref={pageRef}>
    <PageHead title="预定" label="ON HOLD"
      actions={<button type="button" className="link-button head-text" onClick={() => openOrderForm(app)}>新委托</button>}/>
    {people.length ? <div className="summary">
      <span><strong>{people.filter(active).length}</strong> 位客户进行中</span>
      <span>待找 <strong>{wanted}</strong></span>
      <span>已找到 <strong>{found}</strong></span>
    </div> : null}
    <div className="reserve-list">
      {people.length ? people.map(p => <ReservationCard key={p.id} person={p}/>)
        : <div className="empty"><div className="empty-symbol">◫</div>
          <p>还没有预定。客户托你找的专辑按委托记在这里，买到时会提醒你。</p>
          <button type="button" className="primary" onClick={() => openOrderForm(app)}>新委托</button>
        </div>}
    </div>
  </div>;
}
