// 委托页的客户切换：页头下面一排胶囊（全部 + 每位客户，数字是还没交付的张数），横向滑着找；
// 「全部」里每位客户一张摘要卡（进度、封面、金额），点进去才展开专辑清单。只有一位客户时页面不用它。
import {useEffect, useRef} from 'react';
import {useApp} from '../state/AppContext';
import {itemsOf, type ReservePerson} from '../core/reservations';
import {reserveTotals} from '../core/reserve-profit';
import {Cover} from '../components/Cover';
import {ReserveMoney} from './ReserveMoney';
import './ReserveSwitcher.css';

export const openCount = (p: ReservePerson) => itemsOf(p).filter(i => i.status !== 'delivered').length;

export function ReserveChips({people, picked, onPick}: {people: ReservePerson[]; picked: string; onPick: (id: string) => void}) {
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    box.current?.querySelector('[aria-pressed="true"]')?.scrollIntoView({block: 'nearest', inline: 'nearest', behavior: 'smooth'});
  }, [picked]);
  const chip = (id: string, name: string, count: number) => <button type="button" key={id || 'all'} className="reserve-chip"
    aria-pressed={picked === id} onClick={() => onPick(id)}>{name}{count ? <b>{count}</b> : null}</button>;
  return <div className="reserve-chips" ref={box} role="group" aria-label="切换客户">
    {chip('', '全部', 0)}{people.map(p => chip(p.id, p.name, openCount(p)))}
  </div>;
}

const COVERS = 3;

export function ReserveSummaryCard({person, onOpen}: {person: ReservePerson; onOpen: () => void}) {
  const app = useApp();
  const items = itemsOf(person);
  const open = items.filter(i => i.status !== 'delivered');
  const found = open.filter(i => i.status === 'found').length;
  const meta = open.length ? [`${open.length} 张`, found ? `已找到 ${found}` : '', open.length - found ? `待找 ${open.length - found}` : '']
    .filter(Boolean).join('　') : `没有进行中的委托　累计 ${items.length} 张`;
  return <article className="reserve-card reserve-summary" data-id={person.id}>
    <button type="button" className="reserve-summary-head" onClick={onOpen} aria-label={`查看 ${person.name} 的委托，${meta}`}>
      <span className="reserve-summary-name"><strong>{person.name}</strong><span>{meta}</span></span>
      <span className="reserve-summary-covers" aria-hidden="true">{open.slice(0, COVERS).map(i => {
        const rec = i.recordId ? app.rec(i.recordId) : undefined;
        return <span key={i.id} className="reserve-cover"><Cover r={{title: rec?.title || i.title || i.artist, artist: rec?.artist || i.artist, cover: rec?.cover || i.cover || ''}}/></span>;
      })}</span>
      <i aria-hidden="true">›</i>
    </button>
    {open.length ? <ReserveMoney totals={reserveTotals([person], app.rec)} showProfit={app.modules.acquisition}/> : null}
  </article>;
}
