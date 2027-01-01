// 预定页的一位客户：称呼、备注，进行中的委托逐个列出（日期、约定、定金合计与未定张数、进度、逐条专辑及各自定金），
// 委托里的专辑按状态分段、段内按艺人整理（ReserveSections）。交付完的委托折叠在「已完成 N 次委托」里。待找的条目点「找到了」打开添加专辑表单，保存后自动关联；
// 已找到且在库的专辑不分委托汇总成「交付 N 张」（记录售出，渠道固定「私人」，抵扣这几张的定金）。
import {useRef, useState, type ReactNode} from 'react';
import {useApp} from '../state/AppContext';
import {deliveryOf, itemLabel, itemsOf, orderDeposit, orderOpen, viaLabel, type ReserveItem, type ReserveOrder, type ReservePerson} from '../core/reservations';
import {dayText, yuan} from '../core/format';
import {Collapse} from '../components/ui/Collapse/Collapse';
import {openItemForm, openPersonForm} from '../forms/ReservationForms';
import {openAddAlbumsForm, openOrderForm} from '../forms/ReservationOrderForm';
import {ReserveArtRow} from '../forms/ReserveArtRow';
import {ReserveSections} from '../forms/ReserveSections';
import {FoundToggle, StateMark} from '../forms/ReserveStatus';
import {markFound, unmarkFound} from '../forms/ReserveFound';
import '../forms/ReserveFound.css';
import './ReservationCard.css';
import {openSaleForm} from '../forms/SaleForm';
import {openExportList} from '../forms/ExportListForm';
import {itemPrice, itemProfit, percent, reserveTotals, yuanShort} from '../core/reserve-profit';
import {ReserveMoney} from './ReserveMoney';

export function ReservationCard({person}: {person: ReservePerson}) {
  const app = useApp();
  const [history, setHistory] = useState(false);
  const open = person.orders.filter(orderOpen);
  const done = person.orders.filter(o => !orderOpen(o));
  const total = itemsOf(person).length;
  const totals = reserveTotals([person], app.rec);
  // 能交付：已找到、副本仍在库（在途的要等到货）
  const ready = itemsOf(person).filter(i => i.status === 'found' && ['overseas', 'domestic'].includes(app.rec(i.recordId!)?.status ?? ''))
    .map(i => i.recordId!);
  const meta = [open.length ? `进行中 ${open.length} 次委托` : '没有进行中的委托', total ? `累计 ${total} 张` : ''].filter(Boolean).join('　');
  const shownReady = useRef(0);   // 收起途中仍显示原来的张数，不闪成「交付 0 张」
  if (ready.length) shownReady.current = ready.length;
  return <article className="reserve-card" data-id={person.id}>
    <header className="reserve-head">
      <button type="button" className="reserve-name" onClick={() => openPersonForm(app, person)} aria-label={`编辑客户 ${person.name}`}>
        <strong>{person.name}</strong><span>{meta}</span>
      </button>
    </header>
    {person.note ? <p className="reserve-note">{person.note}</p> : null}
    <Collapse open={totals.open > 0}><ReserveMoney totals={totals} showProfit={app.modules.acquisition}/></Collapse>
    {/* 放在名字下面：专辑一多，压在卡片最后就要滑到底才找得到 */}
    <div className="reserve-actions">
      <ActionSlot open={ready.length > 0}><button type="button" className="primary"
        onClick={() => openSaleForm(app, ready, deliveryOf(person, ready))}>交付 {shownReady.current} 张</button></ActionSlot>
      <button type="button" onClick={() => openOrderForm(app, person)}>新委托</button>
      <ActionSlot open={open.length > 0}><button type="button" aria-label={`导出 ${person.name} 的委托清单`}
        onClick={() => openExportList(app, person)}>导出</button></ActionSlot>
    </div>
    {open.map(o => <OrderBlock key={o.id} person={person} order={o}/>)}
    {done.length ? <>
      <button type="button" className="reserve-history" aria-expanded={history} onClick={() => setHistory(h => !h)}>
        已完成 {done.length} 次委托<i aria-hidden="true">›</i>
      </button>
      <Collapse open={history}>{done.slice().reverse().map(o => <OrderBlock key={o.id} person={person} order={o}/>)}</Collapse>
    </> : null}
  </article>;
}

/** 会出现 / 消失的按钮：宽度过渡，旁边的按钮顺势移动（AGENTS.md 红线 6）。 */
function ActionSlot({open, children}: {open: boolean; children: ReactNode}) {
  return <span className={`reserve-slot${open ? ' is-open' : ''}`} inert={!open}><span>{children}</span></span>;
}

function OrderBlock({person, order}: {person: ReservePerson; order: ReserveOrder}) {
  const app = useApp();
  const total = order.items.length;
  const delivered = order.items.filter(i => i.status === 'delivered').length;
  const found = order.items.filter(i => i.status === 'found').length;
  const dep = orderDeposit(order);
  const pct = (n: number) => total ? `${(n / total) * 100}%` : '0%';
  const waiting = total - delivered - found;
  const fmt = (n: number) => yuan(Number(n.toFixed(2)));
  // 定金先说还剩多少：交付时抵掉的部分不用客户再算。一张都没填定金时整行不显示。
  const money = dep.total ? [dep.used ? `定金剩 ${fmt(dep.total - dep.used)} / 共 ${fmt(dep.total)}` : `定金 ${fmt(dep.total)}`,
    dep.legacy ? `含整次定金 ${fmt(dep.legacy)}` : '', dep.unset ? `${dep.unset} 张未定定金` : ''].filter(Boolean).join('　') : '';
  const meta = [order.due ? `约定 ${dayText(order.due)}` : '', order.note].filter(Boolean).join('　');
  return <section className="reserve-order" data-id={order.id}>
    <div className="reserve-order-top">
    <button type="button" className="reserve-order-head" onClick={() => openOrderForm(app, person, order)} aria-label="编辑这次委托">
      <span className="reserve-order-title"><strong>委托 {dayText(order.createdAt)}</strong>{meta ? <span>{meta}</span> : null}</span>
    </button>
    {orderOpen(order) ? <button type="button" className="reserve-add" aria-label="添加专辑"
      onClick={() => openAddAlbumsForm(app, person, order)}>＋ 添加</button> : null}
    </div>
    <div className="reserve-bar" role="img" aria-label={`已交付 ${delivered} 张，已找到 ${found} 张，共 ${total} 张`}>
      <i className="done" style={{width: pct(delivered)}}/><i className="found" style={{width: pct(found)}}/>
    </div>
    <p className="reserve-counts" aria-hidden="true">
      <span className="done">已交付 <b>{delivered}</b></span>
      <span className="found">已找到 <b>{found}</b></span>
      <span className="waiting">待找 <b>{waiting}</b></span>
    </p>
    {money ? <p className="reserve-money">{money}</p> : null}
    <ReserveSections items={order.items} rec={app.rec} profit={app.modules.acquisition}
      row={(item, grouped) => <ItemRow key={item.id} person={person} order={order} item={item} grouped={grouped}/>}/>
  </section>;
}

function ItemRow({person, order, item, grouped}: {person: ReservePerson; order: ReserveOrder; item: ReserveItem; grouped: boolean}) {
  const app = useApp();
  const rec = item.recordId ? app.rec(item.recordId) : undefined;
  const transit = item.status === 'found' && rec?.status === 'transit';
  const target = {personId: person.id, itemId: item.id, name: person.name, label: itemLabel(item), title: item.title, artist: item.artist};
  const detail = [item.title && !grouped ? item.artist : '', item.year, item.requirement, item.note, viaLabel(item)].filter(Boolean).join('　');
  // 填过价格的写「价 · 定金」；留空按全款，只写定金
  const amounts = [item.price !== undefined ? `价 ${yuanShort(Number(item.price))}` : '',
    item.deposit !== undefined ? `定金 ${yuan(Number(item.deposit))}` : ''].filter(Boolean).join('　');
  const gain = app.modules.acquisition && itemPrice(item) !== null ? itemProfit(item, rec, app.state.sales) : null;
  return <ReserveArtRow kind="list" item={item} rec={rec}>
    <button type="button" className="reserve-item-main" onClick={() => openItemForm(app, person, order, item)}>
      <span className="reserve-item-text">
        <strong>{item.title || item.artist}</strong>
        <small>{amounts ? <b>{amounts}</b> : null}{amounts && detail ? '　' : ''}{detail}</small>
        {gain ? <small className={gain.profit < 0 ? 'negative' : 'positive'}>毛利 {yuanShort(gain.profit)}　{percent(gain.rate)}</small> : null}
        {item.status === 'found' && !item.recordId ? <small className="reserve-unlinked">待入库</small> : null}
      </span>
    </button>
    {item.status === 'wanted' || (item.status === 'found' && !item.recordId)
      ? <FoundToggle on={item.status === 'found'} found="已找到" onToggle={on => on ? markFound(app, target) : unmarkFound(app, target)}/>
      : <StateMark status={item.status} transit={transit} found="已找到"/>}
  </ReserveArtRow>;
}
