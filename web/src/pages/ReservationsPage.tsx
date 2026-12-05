// 预定页（「更多 › 记录 › 预定」）：一位预定人一张卡，未交付完的在前（约定日期近的在前），全部交付的排后。
// 增删条目、找到、交付后卡片与条目按 useListFlip 平滑重排，新条目淡入、删掉的原地淡出。
import {useRef} from 'react';
import {useApp} from '../state/AppContext';
import {PageHead} from '../components/PageHead';
import {reservationsOf, type ReservePerson} from '../core/reservations';
import {openPersonForm} from '../forms/ReservationForms';
import {ReservationCard} from './ReservationCard';
import {useListFlip} from './useListFlip';
import './ReservationsPage.css';

const open = (p: ReservePerson) => p.items.some(i => i.status !== 'delivered') || !p.items.length;

export function ReservationsPage() {
  const app = useApp();
  const doc = reservationsOf(app.state.settings);
  const people = [...doc.people].sort((a, b) => Number(open(b)) - Number(open(a))
    || (a.due || '9999').localeCompare(b.due || '9999') || a.createdAt.localeCompare(b.createdAt));
  const items = doc.people.flatMap(p => p.items);
  const wanted = items.filter(i => i.status === 'wanted').length;
  const found = items.filter(i => i.status === 'found').length;
  const pageRef = useRef<HTMLDivElement>(null);
  useListFlip(pageRef, people.map(p => `${p.id}:${p.items.map(i => i.id + i.status).join('.')}`).join(','), 'reserve',
    {selector: '.reserve-item[data-id]'});
  return <div className="reserve-page" ref={pageRef}>
    <PageHead title="预定" label="ON HOLD"
      actions={<button type="button" className="link-button head-text" onClick={() => openPersonForm(app)}>添加预定</button>}/>
    {people.length ? <div className="summary">
      <span><strong>{people.filter(open).length}</strong> 人进行中</span>
      <span>待找 <strong>{wanted}</strong></span>
      <span>已找到 <strong>{found}</strong></span>
    </div> : null}
    <div className="reserve-list">
      {people.length ? people.map(p => <ReservationCard key={p.id} person={p}/>)
        : <div className="empty"><div className="empty-symbol">◫</div>
          <p>还没有预定。朋友托你找的专辑记在这里，买到时会提醒你。</p>
          <button type="button" className="primary" onClick={() => openPersonForm(app)}>添加预定</button>
        </div>}
    </div>
  </div>;
}
