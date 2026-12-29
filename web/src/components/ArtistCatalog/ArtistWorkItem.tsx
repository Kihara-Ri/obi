// 目录里的一部作品：封面 + 标题 + 日期类型 + 收藏状态标记（WorkBadge）；点开就地显示 WorkDetail。
// 未收藏的整行变淡；「选作品」模式下点行即把那张副本关联到这部作品，不展开。
// 详情放在 Collapse 里平滑展开 / 收起，下面的作品行随高度顺势移动；第一次点开才渲染详情，之后保持挂载以便收起动画。
import {useState} from 'react';
import type {ArtistWork, CollectionRecord} from '../../core/artists';
import {workTypeText} from '../../core/artists';
import type {WorkOwnership} from '../../core/work-ownership';
import {Collapse} from '../ui/Collapse';
import {WorkCover} from './WorkCover';
import type {ArtworkGate} from './WorkCover';
import {WorkBadge} from './WorkBadge';
import {WorkDetail} from './WorkDetail';
import type {WorkDetailActions} from './WorkDetail';
import {releaseDateText} from '../../core/release-fields';

export interface WorkItemShared extends WorkDetailActions {
  gate: ArtworkGate;
  /** 正在为这张副本选作品 */
  picking: CollectionRecord | null;
  onToggleWork(mbid: string): void;
}

export interface ArtistWorkItemProps extends WorkItemShared {
  work: ArtistWork;
  own: WorkOwnership;
  open: boolean;
}

export function ArtistWorkItem({work: w, own, open, gate, picking, onToggleWork, ...actions}: ArtistWorkItemProps) {
  const localCover = own.copies.find(c => c.record.cover)?.record.cover ?? null;
  const shown = open && !picking;
  const [mounted, setMounted] = useState(shown);
  if (shown && !mounted) setMounted(true);
  const meta = `${releaseDateText(w.firstReleaseDate) || '日期未知'}${workTypeText(w) ? ` · ${workTypeText(w)}` : ''}`;
  return (
    <li className={`artist-work${shown ? ' expanded' : ''} is-${own.status}`}>
      <button type="button" className="work-row" aria-expanded={picking ? undefined : open}
              aria-label={picking ? `把《${picking.title}》关联到《${w.title}》` : undefined}
              disabled={!!picking && actions.busy === picking.id}
              onClick={() => (picking ? actions.onLink(picking, w) : onToggleWork(w.mbid))}>
        <WorkCover work={w} localCover={localCover} gate={gate}/>
        <span className="work-main">
          <span className="work-title">{w.title}</span>
          <span className="work-meta">{meta}</span>
        </span>
        {picking ? <span className="work-pick" aria-hidden="true">选这部</span>
          : <WorkBadge status={own.status} count={own.copies.length}/>}
      </button>
      <Collapse open={shown}>{mounted ? <WorkDetail work={w} own={own} {...actions}/> : null}</Collapse>
    </li>
  );
}
