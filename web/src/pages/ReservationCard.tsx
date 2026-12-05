// 预定页的一位客户：称呼、备注，进行中的委托逐个列出（日期、约定、定金、进度、逐条专辑），
// 交付完的委托折叠在「已完成 N 次委托」里。待找的条目点「找到了」打开添加专辑表单，保存后自动关联；
// 已找到且在库的专辑不分委托汇总成「交付 N 张」（记录售出，渠道固定「私人」，抵扣涉及委托的定金）。
import {useState} from 'react';
import {useApp} from '../state/AppContext';
import {deliveryOf, itemLabel, itemsOf, orderOpen, shortDate, type ReserveItem, type ReserveOrder, type ReservePerson} from '../core/reservations';
import {yuan} from '../core/format';
import {Collapse} from '../components/ui/Collapse/Collapse';
import {openItemForm, openPersonForm} from '../forms/ReservationForms';
import {openAddAlbumsForm, openOrderForm} from '../forms/ReservationOrderForm';
import {ReserveCover} from '../forms/ReserveAlbumSearch';
import {openRecordForm} from '../forms/RecordForm';
import {openSaleForm} from '../forms/SaleForm';

const STATUS_TEXT = {wanted: '待找', found: '已找到', delivered: '已交付'} as const;

export function ReservationCard({person}: {person: ReservePerson}) {
  const app = useApp();
  const [history, setHistory] = useState(false);
  const open = person.orders.filter(orderOpen);
  const done = person.orders.filter(o => !orderOpen(o));
  const total = itemsOf(person).length;
  // 能交付：已找到、副本仍在库（在途的要等到货）
  const ready = itemsOf(person).filter(i => i.status === 'found' && ['overseas', 'domestic'].includes(app.rec(i.recordId!)?.status ?? ''))
    .map(i => i.recordId!);
  const meta = [open.length ? `进行中 ${open.length} 次委托` : '没有进行中的委托', total ? `累计 ${total} 张` : ''].filter(Boolean).join(' · ');
  return <article className="reserve-card" data-id={person.id}>
    <header className="reserve-head">
      <button type="button" className="reserve-name" onClick={() => openPersonForm(app, person)} aria-label={`编辑客户 ${person.name}`}>
        <strong>{person.name}</strong><span>{meta}</span>
      </button>
    </header>
    {person.note ? <p className="reserve-note">{person.note}</p> : null}
    {open.map(o => <OrderBlock key={o.id} person={person} order={o}/>)}
    {done.length ? <>
      <button type="button" className="reserve-history" aria-expanded={history} onClick={() => setHistory(h => !h)}>
        已完成 {done.length} 次委托<i aria-hidden="true">›</i>
      </button>
      <Collapse open={history}>{done.slice().reverse().map(o => <OrderBlock key={o.id} person={person} order={o}/>)}</Collapse>
    </> : null}
    <footer className="reserve-actions">
      <button type="button" onClick={() => openOrderForm(app, person)}>＋ 新委托</button>
      {ready.length ? <button type="button" className="primary"
        onClick={() => openSaleForm(app, ready, deliveryOf(person, ready))}>交付 {ready.length} 张</button> : null}
    </footer>
  </article>;
}

function OrderBlock({person, order}: {person: ReservePerson; order: ReserveOrder}) {
  const app = useApp();
  const total = order.items.length;
  const delivered = order.items.filter(i => i.status === 'delivered').length;
  const found = order.items.filter(i => i.status === 'found').length;
  const deposit = Number(order.deposit);
  const pct = (n: number) => total ? `${(n / total) * 100}%` : '0%';
  const meta = [order.due ? `约定 ${shortDate(order.due)}` : '',
    deposit ? `定金 ${yuan(deposit)}${order.depositSaleId ? '（已抵扣）' : ''}` : '', order.note].filter(Boolean).join(' · ');
  return <section className="reserve-order" data-id={order.id}>
    <button type="button" className="reserve-order-head" onClick={() => openOrderForm(app, person, order)} aria-label="编辑这次委托">
      <span className="reserve-order-title"><strong>委托 {shortDate(order.createdAt)}</strong>{meta ? <span>{meta}</span> : null}</span>
      <span className="reserve-count"><b>{delivered}</b>/{total}</span>
    </button>
    <div className="reserve-bar" role="img" aria-label={`已交付 ${delivered} 张，已找到 ${found} 张，共 ${total} 张`}>
      <i className="done" style={{width: pct(delivered)}}/><i className="found" style={{width: pct(found)}}/>
    </div>
    <ul className="reserve-items">
      {order.items.map(item => <ItemRow key={item.id} person={person} order={order} item={item}/>)}
    </ul>
    {orderOpen(order) ? <button type="button" className="link-button reserve-add-item"
      onClick={() => openAddAlbumsForm(app, person, order)}>＋ 添加专辑</button> : null}
  </section>;
}

function ItemRow({person, order, item}: {person: ReservePerson; order: ReserveOrder; item: ReserveItem}) {
  const app = useApp();
  const rec = item.recordId ? app.rec(item.recordId) : undefined;
  const where = item.status === 'found' && rec?.status === 'transit' ? '在途' : '';
  return <li className={`reserve-item is-${item.status}`} data-id={item.id}>
    <button type="button" className="reserve-item-main" onClick={() => openItemForm(app, person, order, item)}>
      <ReserveCover item={item}/>
      <span className="reserve-item-text">
        <strong>{item.title || item.artist}</strong>
        <small>{[item.title ? item.artist : '', item.year, item.requirement, item.note].filter(Boolean).join(' · ')}</small>
      </span>
    </button>
    {item.status === 'wanted'
      ? <button type="button" className="reserve-found" onClick={() => openRecordForm(app, undefined, undefined, {personId: person.id, itemId: item.id, name: person.name, label: itemLabel(item), title: item.title, artist: item.artist})}>找到了</button>
      : <span key={item.status} className="reserve-state">{where || STATUS_TEXT[item.status]}</span>}
  </li>;
}
