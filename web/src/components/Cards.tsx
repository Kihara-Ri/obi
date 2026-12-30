import {displayReleaseTitle} from '../core/release-metadata';
// 库存卡片与网格：同一专辑（标题+艺人相同）的副本聚成一组。
// wrap 网格里副本组跨列 = min(副本数, 网格列数)，subgrid 保证与相邻卡片同宽；
// 分组横滑行（flex，见 shelf.css）没有列轨道，副本组改用 --n 定宽。
import {useLayoutEffect, useMemo, useRef} from 'react';
import type {ReactNode} from 'react';
import {labelTags, type AlbumRecord} from '../types';
import {norm} from '../core/search';
import {ArtistButton} from './ArtistButton';
import {AlbumSummary} from './AlbumSummary';
import {UnverifiedTag} from './UnverifiedTag/UnverifiedTag';
import {releasePending} from '../core/lookup';
import {CamIco} from './icons';
import {Cover, PriceCell} from './Cover';
import {useLedger, useShelf} from '../state/AppContext';
import {ReserveTag} from './ReserveTag';
import {SwipeRow} from './ui/SwipeRow';
import type {SwipeAction} from './ui/SwipeRow';
import './Cards.css';

export function AlbumCard({r, page, checked, onSelect, onDetail, onArtist, actions, swipeActions, selecting, swipeHint, onSwipeHint, quantity, photoCount, lotSelection}: {
  r: AlbumRecord; page: string; checked: boolean; quantity?:number; photoCount?:number;
  lotSelection?:{count:number;total:number;change:(n:number)=>void};
  /** 手机列表行左滑露出的操作（有它时手机上行内操作按钮收起） */
  swipeActions?: SwipeAction[];
  /** 选择模式中：停用左滑 */
  selecting?: boolean;
  /** 首次进入时在这一行演示左滑 */
  swipeHint?: boolean;
  onSwipeHint?: () => void;
  onSelect?: (id: string, on: boolean) => void;
  onDetail: (id: string) => void;
  onArtist?: (artist: string) => void;
  actions: ReactNode;
}) {
  const {modules, holder: findHolder} = useLedger();
  const {shelfView} = useShelf();
  const holder = modules.trading && page !== 'trash' ? findHolder(r.id) : undefined;
  const listed = modules.trading && r.listed && page !== 'trash';
  const tags = labelTags(r);   // 与手机列表同一套：地区写成「X版」，包装用中文名
  const quantityBadge = quantity && quantity>1 ? <span className="stock-quantity" role="img" aria-label={`库存 ×${quantity}`} title={`库存 ×${quantity}，进入选择模式选择数量`}>×{quantity}</span> : null;
  const count = photoCount ?? r.photoCount;
  const picker=lotSelection?<select aria-label={`选择 ${r.title} 的数量`} value={lotSelection.count} onChange={e=>lotSelection.change(Number(e.target.value))}>
    {Array.from({length:lotSelection.total+1},(_,n)=><option key={n} value={n}>{n===lotSelection.total?`全部 ${n} 张`:`${n} 张`}</option>)}
  </select>:null;
  const badges = <>
    {listed ? <span className="badge listed">已上架</span> : null}
    {holder ? <ReserveTag hold={holder}/> : null}
    {!modules.circulation && r.status === 'transit' ? <span className="badge transit">历史在途</span> : null}
    {r.cover ? null : <span className="badge nocover">待抓取</span>}
  </>;
  const swipe = swipeActions?.length ? swipeActions : [];
  if (shelfView === 'list') return <SwipeRow as="article" className={'card album-list-card' + (swipe.length ? ' has-swipe' : '')}
      data-id={r.id} actions={swipe} disabled={selecting} hint={swipeHint} onHintShown={onSwipeHint}>
    {/* 手机：行首圆形选择钮（不压在封面上）；桌面仍用封面右上角的 card-check */}
    {picker ? <div className="select-lead lot-picker">{picker}</div> : onSelect ? <label className="select-lead">
      <input type="checkbox" checked={checked} aria-label={`选择 ${r.title}`}
        onChange={e => onSelect(r.id, e.target.checked)}/>
      <span className="select-mark" aria-hidden="true"/>
    </label> : null}
    <AlbumSummary r={r} onDetail={() => onDetail(r.id)} onArtist={onArtist}
      coverOverlay={<>
        {quantityBadge}
        {picker ? <div className="card-check lot-picker">{picker}</div> : onSelect ? <label className="card-check">
          <input type="checkbox" checked={checked} aria-label={`选择 ${r.title}`}
            onChange={e => onSelect(r.id, e.target.checked)}/>
        </label> : null}
        {count ? <span className="photo-flag" title={`有 ${count} 张实物照片`}>{CamIco}{count}</span> : null}
        {/* 手机：已上架收成封面右上角的绿勾（桌面仍是行内「已上架」徽标） */}
        {listed ? <span className="listed-mark" role="img" aria-label="已上架" title="已上架"/> : null}
      </>}
      metadata={<>
        <div className="list-badges">{badges}</div>
      </>}
      money={modules.acquisition ? <><small>买入</small><div className="album-purchase"><PriceCell r={r}/></div></> : undefined}
      actions={<div className="card-actions">{actions}</div>}/>
  </SwipeRow>;
  return (
    <article className="card" data-id={r.id}>
      <div className="cover-wrap">
        {quantityBadge}
        <div className="card-badges">
          {modules.circulation && page === 'overseas' ? <span className="badge overseas">海外</span> : null}
          {badges}
        </div>
        {picker ? <div className="card-check lot-picker">{picker}</div> : onSelect ? (
          <label className="card-check">
            <input type="checkbox" checked={checked} aria-label={`选择 ${r.title}`}
                   onChange={e => onSelect(r.id, e.target.checked)}/>
          </label>
        ) : null}
        {count ? (
          <span className="photo-flag" title={`有 ${count} 张实物照片`}>{CamIco}{count}</span>
        ) : null}
        <Cover r={r}/>
      </div>
      <div className="card-body">
        <button className="card-title" onClick={() => onDetail(r.id)}>{displayReleaseTitle(r.title)}</button>
        <div className="card-artist">{onArtist ? <ArtistButton artist={r.artist} onOpen={onArtist}/> : r.artist}</div>
        <div className="list-badges">{badges}</div>
        {tags.length || releasePending(r) ? (
          <div className="card-tags">{tags.map(t => <span key={t} className="card-edt">{t}</span>)}<UnverifiedTag r={r}/></div>
        ) : null}
        {modules.acquisition ? <div className="card-price"><PriceCell r={r}/></div> : null}
      </div>
      <div className="card-actions">{actions}</div>
    </article>
  );
}

// 网格：副本分组 + 跨列修正（窗口宽度变化会改变列数，随 resize 重算）
export function CardGrid({records, renderCard, groupCopies = true}: {
  records: AlbumRecord[]; renderCard: (r: AlbumRecord) => ReactNode; groupCopies?: boolean | 'adjacent';
}) {
  const ref = useRef<HTMLDivElement>(null);

  const runs = useMemo(() => {
    if (!groupCopies) return records.map(record => [record]);
    // 时间线只合并同日相邻副本，避免把中间的其他专辑挤出原顺序。
    const map = new Map<string | number, AlbumRecord[]>();
    let previousAlbum = '';
    let run = 0;
    for (const r of records) {
      const album = norm(r.title) + '␟' + norm(r.artist);
      const runKey = groupCopies === 'adjacent' ? `${r.date?.slice(0, 10) ?? ''}␟${album}` : album;
      if (previousAlbum !== runKey) run++;
      previousAlbum = runKey;
      const k = groupCopies === 'adjacent' ? run : album;
      if (!map.has(k)) map.set(k, []);
      map.get(k)!.push(r);
    }
    return [...map.values()];
  }, [records, groupCopies]);

  useLayoutEffect(() => {
    const fix = () => {
      const g = ref.current;
      if (!g) return;
      const groups = [...g.querySelectorAll<HTMLElement>('.copy-group')];
      // 横滑行（flex）没有列数概念，副本组直接按副本数定宽。
      // 两种模式都先解除旧定位再测量：布局切换时旧 span / 旧 --n 会污染读数。
      let hrow = false;
      try { hrow = getComputedStyle(g).display === 'flex'; } catch { /* 无样式时兜底 */ }
      if (hrow) {
        groups.forEach(cg => {
          cg.style.gridColumn = '';
          cg.style.setProperty('--n', String(Math.max(1, cg.children.length)));
        });
        return;
      }
      groups.forEach(cg => { cg.style.gridColumn = 'span 1'; cg.style.setProperty('--n', ''); });
      let cols = 3;
      try { cols = getComputedStyle(g).gridTemplateColumns.split(' ').length; } catch { /* 无样式时兜底 */ }
      groups.forEach(cg => {
        cg.style.gridColumn = `span ${Math.max(1, Math.min(cg.children.length, cols))}`;
      });
    };
    fix();
    window.addEventListener('resize', fix);
    return () => window.removeEventListener('resize', fix);
  });

  return (
    <div className="grid" ref={ref}>
      {runs.map(run => run.length > 1 ? (
        <div className="copy-group" key={run[0].id} title="同一专辑的多张副本">
          {run.map(renderCard)}
        </div>
      ) : run.map(renderCard))}
    </div>
  );
}
