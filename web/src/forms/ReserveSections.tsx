// 一次委托的清单按状态分段（2026-12-31 用户定案）：待找展开排最前，已找到、已交付各收成一行（张数 + 一句话 + 封面叠），点开才逐张列出。
// 段内仍按艺人整理（ArtistGroups）。待找清空时已找到自动展开；整次交付完的（在「已完成」里）已交付直接展开。
// 展开过的段不因张数变化自己合上。只给委托卡片用；「想要」页是另一套。
import {useState, type ReactNode} from 'react';
import {Collapse} from '../components/ui/Collapse/Collapse';
import {Chevron} from '../components/ui';
import {Cover} from '../components/Cover';
import {useLatched} from '../hooks/useLatched';
import type {AlbumRecord} from '../types';
import type {ReserveItem} from '../core/reservations';
import {reserveSections} from '../core/reserve-sections';
import {ArtistGroups} from './ReserveGroups';
import './ReserveSections.css';

type Row = (item: ReserveItem, grouped: boolean) => ReactNode;

export function ReserveSections({items, rec, profit, row}: {
  items: ReserveItem[];
  rec: (id: string) => AlbumRecord | undefined;
  /** 开了成本模块时，已交付那行提到毛利 */
  profit: boolean;
  row: Row;
}) {
  const {wanted, found, delivered, foundNote} = reserveSections(items, id => rec(id)?.status);
  const linked = (i: ReserveItem) => i.recordId ? rec(i.recordId) : undefined;
  const count = useLatched(wanted.length, wanted.length > 0);
  return <>
    <Collapse open={wanted.length > 0}>
      <h3 className="reserve-section-title">待找 <b>{count}</b></h3>
      <ul className="reserve-items"><ArtistGroups items={wanted} row={row}/></ul>
    </Collapse>
    <Fold title="已找到" note={foundNote} items={found} auto={!wanted.length} rec={linked} row={row}/>
    <Fold title="已交付" note={profit ? '展开看定金和毛利' : '展开看定金'} items={delivered}
      auto={!wanted.length && !found.length} rec={linked} row={row}/>
  </>;
}

function Fold({title, note, items, auto, rec, row}: {
  title: string; note: string; items: ReserveItem[]; auto: boolean;
  rec: (item: ReserveItem) => AlbumRecord | undefined; row: Row;
}) {
  const [choice, setChoice] = useState<boolean>();
  if (auto && items.length && choice === undefined) setChoice(true);
  const open = choice ?? false;
  const shown = useLatched({count: items.length, note, covers: items.slice(0, 4)}, items.length > 0);
  return <Collapse open={items.length > 0}>
    <button type="button" className="reserve-fold" aria-expanded={open} onClick={() => setChoice(!open)}>
      <span className="reserve-fold-text">
        <strong>{title} <b>{shown.count}</b></strong>
        {shown.note ? <small>{shown.note}</small> : null}
      </span>
      <span className="reserve-fold-covers" aria-hidden="true">
        {shown.covers.map(i => <span key={i.id} className="reserve-cover">
          <Cover r={{title: i.title || i.artist, artist: i.artist, cover: rec(i)?.cover || i.cover || ''}}/>
        </span>)}
      </span>
      <Chevron dir="right" open={open}/>
    </button>
    <Collapse open={open}><ul className="reserve-items"><ArtistGroups items={items} row={row}/></ul></Collapse>
  </Collapse>;
}
