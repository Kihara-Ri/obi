// 「想要」（#wanted）和「委托」（#reserve）两个独立页面，从「更多」各自进入（2026-12-30 用户定案，取代同页分段切换）。
// 想要：自己想找的专辑（WantedList）。委托：一位客户一张卡，客户长期保留，时不时来一次新委托；
// 有进行中委托的客户在前（最近的约定日期在前），没有的排后。页头动作：「添加」/「新委托」。
// 增删条目、找到、交付后条目按 useListFlip 平滑重排。
import {useRef} from 'react';
import {useApp} from '../state/AppContext';
import {PageHead} from '../components/PageHead';
import {itemsOf, mineOwner, orderOpen, reservationsOf, type ReservePerson} from '../core/reservations';
import {openAddAlbumsForm, openOrderForm} from '../forms/ReservationOrderForm';
import {ReservationCard} from './ReservationCard';
import {WantedList} from './WantedList';
import {useListFlip} from './useListFlip';
import './ReservationsPage.css';

const active = (p: ReservePerson) => p.orders.some(orderOpen);
const nextDue = (p: ReservePerson) => p.orders.filter(orderOpen).map(o => o.due || '9999').sort()[0] ?? '9999';

export function ReservationsPage({mine = false}: {mine?: boolean}) {
  const app = useApp();
  const doc = reservationsOf(app.state.settings);
  const people = [...doc.people].sort((a, b) => Number(active(b)) - Number(active(a))
    || nextDue(a).localeCompare(nextDue(b)) || a.createdAt.localeCompare(b.createdAt));
  const items = doc.people.flatMap(itemsOf);
  const wanted = items.filter(i => i.status === 'wanted').length;
  const found = items.filter(i => i.status === 'found').length;
  const pageRef = useRef<HTMLDivElement>(null);
  useListFlip(pageRef, `${doc.mine.map(i => i.id + i.status + (i.recordId ? '' : '?')).join('.')}/` + people.map(p => `${p.id}:${p.orders.map(o => o.id + ':' + o.items.map(i => i.id + i.status + (i.recordId ? '' : '?')).join('.')).join('|')}`).join(','),
    mine ? 'wanted' : 'reserve', {selector: '.reserve-item[data-id]'});
  const addMine = () => { const {person, order} = mineOwner(doc); openAddAlbumsForm(app, person, order); };
  return <div className="reserve-page" ref={pageRef}>
    <PageHead title={mine ? '想要' : '委托'} label={mine ? 'WANTED' : 'ORDERS'}
      actions={<button type="button" className="link-button head-text" onClick={() => mine ? addMine() : openOrderForm(app)}>
        {mine ? '添加' : '新委托'}</button>}/>
    {mine ? <WantedList/> : <>
        {people.length ? <div className="summary">
          <span><strong>{people.filter(active).length}</strong> 位客户进行中</span>
          <span>待找 <strong>{wanted}</strong></span>
          <span>已找到 <strong>{found}</strong></span>
        </div> : null}
        <div className="reserve-list">
          {people.length ? people.map(p => <ReservationCard key={p.id} person={p}/>)
            : <div className="empty"><div className="empty-symbol">◫</div>
              <p>还没有委托。客户托你找的专辑按委托记在这里，买到时会提醒你。</p>
              <button type="button" className="primary" onClick={() => openOrderForm(app)}>新委托</button>
            </div>}
        </div>
      </>}
  </div>;
}
