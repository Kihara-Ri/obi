// 预定页的一位预定人：称呼、约定日期、定金，进度条（已交付 / 已找到 / 共几张），逐条专辑与状态。
// 待找的条目点「找到了」打开添加专辑表单，保存后自动关联；已找到且在库的专辑可一起「交付」
// （打开记录售出，渠道固定「私人」，买家带入称呼，首次交付显示定金抵扣）。
import {useApp} from '../state/AppContext';
import {deliveryOf, itemLabel, type ReserveItem, type ReservePerson} from '../core/reservations';
import {yuan} from '../core/format';
import {openItemForm, openPersonForm} from '../forms/ReservationForms';
import {openRecordForm} from '../forms/RecordForm';
import {openSaleForm} from '../forms/SaleForm';

const STATUS_TEXT = {wanted: '待找', found: '已找到', delivered: '已交付'} as const;
const shortDate = (d: string) => d ? d.slice(5).replace('-', '/') : '';

export function ReservationCard({person}: {person: ReservePerson}) {
  const app = useApp();
  const total = person.items.length;
  const delivered = person.items.filter(i => i.status === 'delivered').length;
  const found = person.items.filter(i => i.status === 'found').length;
  // 能交付：已找到、副本仍在库（在途的要等到货）
  const ready = person.items.filter(i => i.status === 'found' && ['overseas', 'domestic'].includes(app.rec(i.recordId!)?.status ?? ''))
    .map(i => i.recordId!);
  const deposit = Number(person.deposit);
  const pct = (n: number) => total ? `${(n / total) * 100}%` : '0%';
  const meta = [person.due ? `约定 ${shortDate(person.due)}` : '',
    deposit ? `定金 ${yuan(deposit)}${person.depositSaleId ? '（已抵扣）' : ''}` : ''].filter(Boolean).join(' · ');
  return <article className="reserve-card" data-id={person.id}>
    <header className="reserve-head">
      <button type="button" className="reserve-name" onClick={() => openPersonForm(app, person)} aria-label={`编辑 ${person.name} 的预定`}>
        <strong>{person.name}</strong>{meta ? <span>{meta}</span> : null}
      </button>
      <span className="reserve-count"><b>{delivered}</b>/{total}</span>
    </header>
    <div className="reserve-bar" role="img" aria-label={`已交付 ${delivered} 张，已找到 ${found} 张，共 ${total} 张`}>
      <i className="done" style={{width: pct(delivered)}}/><i className="found" style={{width: pct(found)}}/>
    </div>
    {person.note ? <p className="reserve-note">{person.note}</p> : null}
    <ul className="reserve-items">
      {person.items.map(item => <ItemRow key={item.id} person={person} item={item}/>)}
    </ul>
    <footer className="reserve-actions">
      <button type="button" onClick={() => openItemForm(app, person)}>＋ 添加专辑</button>
      {ready.length ? <button type="button" className="primary"
        onClick={() => openSaleForm(app, ready, deliveryOf(person))}>交付 {ready.length} 张</button> : null}
    </footer>
  </article>;
}

function ItemRow({person, item}: {person: ReservePerson; item: ReserveItem}) {
  const app = useApp();
  const rec = item.recordId ? app.rec(item.recordId) : undefined;
  const where = item.status === 'found' && rec?.status === 'transit' ? '在途' : '';
  return <li className={`reserve-item is-${item.status}`} data-id={item.id}>
    <button type="button" className="reserve-item-main" onClick={() => openItemForm(app, person, item)}>
      <i className="reserve-dot" aria-hidden="true"/>
      <span className="reserve-item-text">
        <strong>{item.title || item.artist}</strong>
        <small>{[item.title ? item.artist : '', item.requirement, item.note].filter(Boolean).join(' · ')}</small>
      </span>
    </button>
    {item.status === 'wanted'
      ? <button type="button" className="reserve-found" onClick={() => openRecordForm(app, undefined, undefined, {personId: person.id, itemId: item.id, name: person.name, label: itemLabel(item), title: item.title, artist: item.artist})}>找到了</button>
      : <span key={item.status} className="reserve-state">{where || STATUS_TEXT[item.status]}</span>}
  </li>;
}
