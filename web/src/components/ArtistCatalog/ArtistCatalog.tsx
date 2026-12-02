// 艺人作品目录：「作品」标题 + 收藏筛选（全部 / 已收藏 / 待确认）+ 胶囊分类（带数量）+ 读取进度 + 作品列表。
// 「选作品」模式（为一张副本挑作品）顶部固定一条提示，点哪部就关联到哪部。手机为列表行，桌面为封面网格。
// 读取 / 核对 / 出错提示用 Collapse 平滑收放；换分类或筛选时列表淡入。「选作品」提示条与筛选叠在同一格里交叉淡化。
// 桌面点开作品改占整行、进出「选作品」时网格会重排：换位前记下各作品位置，换位后用 FLIP（core/flip）平移回去。
import {useLayoutEffect, useRef, useState} from 'react';
import {CATEGORY_LABELS, CATEGORY_ORDER} from '../../core/artists';
import {captureRects, playFlip} from '../../core/flip';
import type {Rects} from '../../core/flip';
import type {ArtistWork, CatalogCategory, ReleaseCheckStatus} from '../../core/artists';
import type {OwnershipView, WorkOwnership} from '../../core/work-ownership';
import {useLatched} from '../../hooks/useLatched';
import {Seg} from '../ui';
import {Collapse} from '../ui/Collapse';
import {ArtistWorkItem} from './ArtistWorkItem';
import type {WorkItemShared} from './ArtistWorkItem';
import {AskIcon, CheckIcon} from './WorkBadge';
import './ArtistCatalog.css';
import './WorkDetail.css';
import {isMobileLayout} from '../../core/media';

export interface ArtistCatalogProps {
  works: ArtistWork[];
  complete: boolean;
  progress: {loaded: number; total: number | null; refreshing: boolean} | null;
  /** 按发行版 / 条码核对所属作品的进度 */
  check: ReleaseCheckStatus;
  onRetryCheck(): void;
  pageError: string | null;
  category: CatalogCategory;
  expanded: string | null;
  ownership: OwnershipView;
  item: WorkItemShared;
  onCategory(v: CatalogCategory): void;
  onRetryPage(): void;
  onCancelPick(): void;
}

type Filter = 'all' | 'owned' | 'pending';
const NONE: WorkOwnership = {status: 'none', copies: [], pending: []};

export function ArtistCatalog(props: ArtistCatalogProps) {
  const {works, complete, progress, check, pageError, category, expanded, ownership, item} = props;
  const [filter, setFilter] = useState<Filter>('all');
  const listRef = useRef<HTMLUListElement>(null);
  const flipRef = useRef<Rects | null>(null);
  // 点开的作品或「选作品」状态一变，桌面网格就会重排：渲染时 DOM 还是旧布局，先记位置，提交后播 FLIP
  const layoutKey = `${expanded ?? ''}|${item.picking?.id ?? ''}`;
  const lastLayout = useRef(layoutKey);
  if (lastLayout.current !== layoutKey) {
    lastLayout.current = layoutKey;
    if (listRef.current && !isMobileLayout()) flipRef.current = captureRects(listRef.current.children);
  }
  useLayoutEffect(() => {
    const before = flipRef.current;
    flipRef.current = null;
    if (before) playFlip(before, listRef.current?.querySelector('.artist-work.expanded'));
  }, [layoutKey]);
  const picking = useLatched(item.picking, !!item.picking);
  const own = (w: ArtistWork) => ownership.byWork.get(w.mbid) ?? NONE;
  const keep = (w: ArtistWork) => item.picking || filter === 'all'
    || (filter === 'owned' ? own(w).copies.length > 0 : own(w).pending.length > 0);
  // 提示行收起时带着原文字收（useLatched），不先变空
  const shownProgress = useLatched(progress, !!progress);
  const shownCheck = useLatched(check, check.failed || !!check.left);
  const shownError = useLatched(pageError, !!pageError);
  const shown = works.filter(w => w.category === category && keep(w));
  const filters = [
    {value: 'all', label: '全部'},
    {value: 'owned', label: <>{CheckIcon}已收藏 {ownership.ownedWorks}</>, ariaLabel: `已收藏 ${ownership.ownedWorks} 部`,
     disabled: !ownership.ownedWorks && filter !== 'owned'},
    {value: 'pending', label: <>{AskIcon}待确认 {ownership.pendingWorks}</>, ariaLabel: `待确认 ${ownership.pendingWorks} 部`,
     disabled: !ownership.pendingWorks && filter !== 'pending'},
  ];

  return (
    <section className="profile-catalog" aria-label="作品">
      <h4 className="catalog-title">作品{complete ? <small>{works.length}</small> : null}</h4>
      <div className={`catalog-mode${item.picking ? ' is-picking' : ''}`}>
        <div className={`catalog-picking${item.picking ? ' is-on' : ''}`} role="status" inert={!item.picking}>
          <span>{picking ? `为《${picking.title}》选一部作品` : ''}</span>
          <button type="button" className="quiet" onClick={props.onCancelPick}>取消</button>
        </div>
        <div className={`catalog-mode-filter${item.picking ? '' : ' is-on'}`} inert={!!item.picking}>
          <Seg className="catalog-filter" ariaLabel="收藏筛选" options={filters} value={filter} onValue={v => setFilter(v as Filter)}/>
        </div>
      </div>
      <div className="artist-cats" role="tablist" aria-label="作品分类">
        {CATEGORY_ORDER.map(c => (
          <button key={c} type="button" role="tab" aria-selected={category === c}
                  className={`artist-cat${category === c ? ' on' : ''}`} onClick={() => props.onCategory(c)}>
            {CATEGORY_LABELS[c]}<b>{works.filter(w => w.category === c && keep(w)).length}{complete ? '' : '+'}</b>
          </button>
        ))}
      </div>
      <div className="catalog-status">
        <Collapse open={!!progress}>
          <p className="profile-note" role="status">
            {shownProgress?.refreshing ? '正在更新资料…' : '正在读取作品…'}
            已读取 {shownProgress?.loaded ?? 0} / {shownProgress?.total ?? '？'} 项作品
          </p>
        </Collapse>
        <Collapse open={check.failed}>
          <p className="profile-banner warn" role="alert">
            资料库繁忙，还有 {shownCheck.left} 张副本没核对发行版，先按专辑名标为待确认。
            <button type="button" className="quiet" onClick={props.onRetryCheck}>重试</button>
          </p>
        </Collapse>
        <Collapse open={!check.failed && !!check.left}>
          <p className="profile-note" role="status">
            {shownCheck.retrying ? `资料库繁忙，稍后自动重试核对 ${shownCheck.left} 张副本…` : `正在按发行版和条码核对 ${shownCheck.left} 张副本…`}
          </p>
        </Collapse>
        <Collapse open={!!pageError}>
          <p className="profile-banner err" role="alert">
            {shownError} <button type="button" className="quiet" onClick={props.onRetryPage}>重试</button>
          </p>
        </Collapse>
      </div>
      {!progress && !pageError && !complete && !works.length ? <p className="profile-note">正在读取作品…</p> : null}
      {shown.length ? (
        <ul className="work-list" key={`${category}:${filter}`} ref={listRef}>
          {shown.map(w => (
            <ArtistWorkItem key={w.mbid} {...item} work={w} own={own(w)} open={expanded === w.mbid}/>
          ))}
        </ul>
      ) : complete || filter !== 'all' ? (
        <p className="profile-note">{filter === 'owned' ? '这个分类里还没有收藏。'
          : filter === 'pending' ? '这个分类里没有待确认的副本。' : '当前分类暂无收录作品。'}</p>
      ) : null}
    </section>
  );
}
