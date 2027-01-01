// 「想要」（#wanted）和「委托」（#reserve）两个独立页面，从「更多」各自进入（2026-12-30 用户定案，取代同页分段切换）。
// 想要：自己想找的专辑（WantedList）。委托：一位客户一张卡，客户长期保留，时不时来一次新委托；
// 有进行中委托的客户在前（最近的约定日期在前），没有的排后。页头动作：「添加」/「新委托」。
// 增删条目、找到、交付后条目按 useListFlip 平滑重排。
// 两位以上客户时顶部按客户切换（ReserveSwitcher）：「全部」只放总览和摘要卡，选中一位才展开专辑。
import {useRef, useState} from 'react';
import {useApp} from '../state/AppContext';
import {PageHead} from '../components/PageHead';
import {itemsOf, mineOwner, orderOpen, reservationsOf, type ReservePerson} from '../core/reservations';
import {openAddAlbumsForm, openOrderForm} from '../forms/ReservationOrderForm';
import {ReservationCard} from './ReservationCard';
import {ReserveMoney} from './ReserveMoney';
import {ReserveChips, ReserveSummaryCard} from './ReserveSwitcher';
import {reserveTotals} from '../core/reserve-profit';
import {WantedList} from './WantedList';
import {useListFlip} from './useListFlip';
import './ReservationsPage.css';

const active = (p: ReservePerson) => p.orders.some(orderOpen);
const nextDue = (p: ReservePerson) => p.orders.filter(orderOpen).map(o => o.due || '9999').sort()[0] ?? '9999';
let lastPicked = '';   // 离开页面再回来还停在刚才那位客户

export function ReservationsPage({mine = false}: {mine?: boolean}) {
  const app = useApp();
  const doc = reservationsOf(app.state.settings);
  const people = [...doc.people].sort((a, b) => Number(active(b)) - Number(active(a))
    || nextDue(a).localeCompare(nextDue(b)) || a.createdAt.localeCompare(b.createdAt));
  const items = doc.people.flatMap(itemsOf);
  const wanted = items.filter(i => i.status === 'wanted').length;
  const found = items.filter(i => i.status === 'found').length;
  const pageRef = useRef<HTMLDivElement>(null);
  const [picked, setPicked] = useState(lastPicked);
  const many = people.length > 1;
  const one = many ? people.find(p => p.id === picked) : people[0];
  const pick = (id: string) => {
    lastPicked = id; setPicked(id);
    if (window.scrollY > 0) window.scrollTo({top: 0, behavior: 'smooth'});
  };
  useListFlip(pageRef, `${doc.mine.map(i => i.id + i.status + (i.recordId ? '' : '?')).join('.')}/` + people.map(p => `${p.id}:${p.orders.map(o => o.id + ':' + o.items.map(i => i.id + i.status + (i.recordId ? '' : '?')).join('.')).join('|')}`).join(','),
    mine ? 'wanted' : `reserve:${one?.id ?? ''}`,
    // 收起的分段里那几行不算在页面上：挪进去的条目原地淡出，而不是凭空消失
    {selector: '.reserve-item[data-id]:not(.collapse:not(.is-open) .reserve-item)'});
  const addMine = () => { const {person, order} = mineOwner(doc); openAddAlbumsForm(app, person, order); };
  return <div className="reserve-page" ref={pageRef}>
    <PageHead title={mine ? '想要' : '委托'} label={mine ? 'WANTED' : 'ORDERS'}
      actions={<button type="button" className="link-button head-text" onClick={() => mine ? addMine() : openOrderForm(app)}>
        {mine ? '添加' : '新委托'}</button>}/>
    {mine ? <WantedList/> : <>
        {many ? <ReserveChips people={people} picked={one?.id ?? ''} onPick={pick}/> : null}
        <div className="reserve-view" key={one?.id ?? 'all'}>
          {many && !one ? <article className="reserve-card reserve-overview">
            <p className="reserve-money">{people.filter(active).length} 位进行中　待找 {wanted}　已找到 {found}</p>
            <ReserveMoney totals={reserveTotals(people, app.rec)} showProfit={app.modules.acquisition} total/>
          </article> : null}
          <div className="reserve-list">
            {one ? <ReservationCard person={one}/>
              : people.length ? people.map(p => <ReserveSummaryCard key={p.id} person={p} onOpen={() => pick(p.id)}/>)
              : <div className="empty"><div className="empty-symbol">◫</div>
                <p>还没有委托。客户托你找的专辑按委托记在这里，买到时会提醒你。</p>
                <button type="button" className="primary" onClick={() => openOrderForm(app)}>新委托</button>
              </div>}
          </div>
        </div>
      </>}
  </div>;
}
