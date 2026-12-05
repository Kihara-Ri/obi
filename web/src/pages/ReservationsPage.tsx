// 找专辑页（「更多 › 记录 › 找专辑」，路由仍是 #reserve）：顶部「想要｜委托」切换，记住上次的一侧。
// 想要：自己想找的专辑（WantedList）。委托：一位客户一张卡，客户长期保留，时不时来一次新委托；
// 有进行中委托的客户在前（最近的约定日期在前），没有的排后。页头动作随一侧变：「添加」/「新委托」。
// 切换走 TabPanel 的方向滑入；增删条目、找到、交付后条目按 useListFlip 平滑重排。
import {useRef, useState} from 'react';
import {useApp} from '../state/AppContext';
import {PageHead} from '../components/PageHead';
import {Seg} from '../components/ui/Seg';
import {TabPanel} from '../components/ui/TabPanel/TabPanel';
import {itemsOf, mineOwner, orderOpen, reservationsOf, type ReservePerson} from '../core/reservations';
import {prefs} from '../core/prefs';
import {openAddAlbumsForm, openOrderForm} from '../forms/ReservationOrderForm';
import {ReservationCard} from './ReservationCard';
import {WantedList} from './WantedList';
import {useListFlip} from './useListFlip';
import './ReservationsPage.css';

type Tab = 'mine' | 'orders';
const TABS: Tab[] = ['mine', 'orders'];
const active = (p: ReservePerson) => p.orders.some(orderOpen);
const nextDue = (p: ReservePerson) => p.orders.filter(orderOpen).map(o => o.due || '9999').sort()[0] ?? '9999';

export function ReservationsPage() {
  const app = useApp();
  const doc = reservationsOf(app.state.settings);
  const [tab, setTabState] = useState<Tab>(() => prefs.get('reserve-tab') === 'orders' ? 'orders' : 'mine');
  const setTab = (t: Tab) => { setTabState(t); prefs.set('reserve-tab', t); };
  const people = [...doc.people].sort((a, b) => Number(active(b)) - Number(active(a))
    || nextDue(a).localeCompare(nextDue(b)) || a.createdAt.localeCompare(b.createdAt));
  const items = doc.people.flatMap(itemsOf);
  const wanted = items.filter(i => i.status === 'wanted').length;
  const found = items.filter(i => i.status === 'found').length;
  const mineWanted = doc.mine.filter(i => i.status === 'wanted').length;
  const pageRef = useRef<HTMLDivElement>(null);
  useListFlip(pageRef, `${tab}/${doc.mine.map(i => i.id + i.status).join('.')}/` + people.map(p => `${p.id}:${p.orders.map(o => o.id + ':' + o.items.map(i => i.id + i.status).join('.')).join('|')}`).join(','),
    'reserve', {selector: '.reserve-item[data-id]'});
  const addMine = () => { const {person, order} = mineOwner(doc); openAddAlbumsForm(app, person, order); };
  return <div className="reserve-page" ref={pageRef}>
    <PageHead title="找专辑" label="WANTED"
      actions={<button type="button" className="link-button head-text" onClick={() => tab === 'mine' ? addMine() : openOrderForm(app)}>
        {tab === 'mine' ? '添加' : '新委托'}</button>}/>
    <Seg className="reserve-tabs" ariaLabel="找专辑" persistKey="reserve-tab" value={tab} onValue={v => setTab(v as Tab)}
      options={[{value: 'mine', label: `想要${mineWanted ? ` ${mineWanted}` : ''}`},
        {value: 'orders', label: `委托${wanted + found ? ` ${wanted + found}` : ''}`}]}/>
    <TabPanel value={tab} order={TABS}>
      {tab === 'mine' ? <WantedList/> : <>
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
    </TabPanel>
  </div>;
}
