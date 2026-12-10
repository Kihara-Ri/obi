// 找专辑页「想要」：自己想找的专辑。一张卡逐条列出待找的（封面、专辑名、艺人、年份、「找到了」），
// 已入手的收进「已入手 N 张」（Collapse）。两边都按艺人自动整理（ArtistGroups）。添加走专辑搜索（只确认专辑，版本等买到后扫条码定）；
// 「找到了」打开添加专辑，保存后记为已入手。和客户委托不同：不挡上架，不交付。
import {useState} from 'react';
import {useApp} from '../state/AppContext';
import {ME, itemLabel, mineOwner, reservationsOf, viaLabel, type ReserveItem} from '../core/reservations';
import {Collapse} from '../components/ui/Collapse/Collapse';
import {openItemForm} from '../forms/ReservationForms';
import {openAddAlbumsForm} from '../forms/ReservationOrderForm';
import {ReserveCover} from '../forms/ReserveAlbumSearch';
import {ArtistGroups} from '../forms/ReserveGroups';
import {FoundToggle, StateMark} from '../forms/ReserveStatus';
import {markFound, unmarkFound} from '../forms/ReserveFound';

export function WantedList() {
  const app = useApp();
  const doc = reservationsOf(app.state.settings);
  const [history, setHistory] = useState(false);
  const {person, order} = mineOwner(doc);
  const wanted = doc.mine.filter(i => i.status === 'wanted');
  const got = doc.mine.filter(i => i.status !== 'wanted').reverse();
  const add = () => openAddAlbumsForm(app, person, order);
  if (!doc.mine.length) return <div className="empty"><div className="empty-symbol">◫</div>
    <p>还没有想要的专辑。搜专辑名或艺人加进来，买到时扫条码定版本，会自动记为已入手。</p>
    <button type="button" className="primary" onClick={add}>添加专辑</button>
  </div>;
  const mineTarget = (item: ReserveItem) => ({personId: ME, itemId: item.id, name: '我', label: itemLabel(item), title: item.title, artist: item.artist});
  const row = (item: ReserveItem, grouped: boolean) => <li key={item.id} className={`reserve-item is-${item.status}`} data-id={item.id}>
    <button type="button" className="reserve-item-main" onClick={() => openItemForm(app, person, order, item)}>
      <ReserveCover item={item} fly={`item:${item.id}`}/>
      <span className="reserve-item-text">
        <strong>{item.title || item.artist}</strong>
        <small>{[item.title && !grouped ? item.artist : '', item.year, item.requirement, item.note, viaLabel(item)].filter(Boolean).join(' · ')}</small>
      </span>
    </button>
    {item.status === 'wanted' || (item.status === 'found' && !item.recordId)
      ? <FoundToggle on={item.status === 'found'} found="已入手" onToggle={on => on ? markFound(app, mineTarget(item)) : unmarkFound(app, mineTarget(item))}/>
      : <StateMark status={item.status} found="已入手"/>}
  </li>;
  return <article className="reserve-card reserve-mine">
    {wanted.length ? <ul className="reserve-items"><ArtistGroups items={wanted} row={row}/></ul>
      : <p className="reserve-hint">想要的都已入手。</p>}
    <button type="button" className="link-button reserve-add-item" onClick={add}>＋ 添加专辑</button>
    {got.length ? <>
      <button type="button" className="reserve-history" aria-expanded={history} onClick={() => setHistory(h => !h)}>
        已入手 {got.length} 张<i aria-hidden="true">›</i>
      </button>
      <Collapse open={history}><ul className="reserve-items"><ArtistGroups items={got} row={row}/></ul></Collapse>
    </> : null}
  </article>;
}
