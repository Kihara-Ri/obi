// 找专辑搜索结果里的一张（专辑搜索结果与艺人作品共用）：一行分三块，各管各的——
// 封面：点开全局灯箱（.cover-zoom，从缩略图的位置放大，同一列表里左右翻看）；
// 中间文字：就地展开 / 收起这张的详情（ReserveAlbumDetail，Collapse 高度过渡，第一次展开才读取，之后保持挂载以便收起动画）；
// 右侧圆钮：选中 / 取消（勾 / 加号图标）。所在列表需带 .cover-zoom-group，灯箱才能按列表翻看。
import {useState, type ReactNode} from 'react';
import type {PickedAlbum} from '../core/reservations';
import {Collapse} from '../components/ui/Collapse/Collapse';
import {Chevron} from '../components/ui/Chevron';
import {ReserveCover} from './ReserveAlbumSearch';
import {ReserveAlbumDetail} from './ReserveAlbumDetail';
import {CheckIco, PlusIco} from '../components/icons';

export function ReserveHit({pick, cover, full, meta, facts, on, onToggle}: {
  pick: PickedAlbum; meta: string; on: boolean; onToggle: (a: PickedAlbum) => void;
  /** 列表里显示的封面地址（缺省用 pick.cover）与灯箱大图地址 */
  cover?: string; full?: string;
  /** 详情顶部的事实行（首发日期、类型等） */
  facts?: ReactNode;
}) {
  const [open, setOpen] = useState(false);
  const [mounted, setMounted] = useState(false);
  const toggleOpen = () => { setOpen(o => !o); setMounted(true); };
  return <li className={`reserve-hit-item${open ? ' is-open' : ''}`}>
    <div className={`reserve-hit${on ? ' is-picked' : ''}`}>
      <ReserveCover item={{...pick, cover: cover ?? pick.cover}} full={full ?? ''}/>
      <button type="button" className="reserve-hit-main" aria-expanded={open} onClick={toggleOpen}>
        <span className="reserve-item-text"><strong>{pick.title}</strong><small>{meta}</small></span>
        <Chevron/>
      </button>
      <button type="button" className="reserve-check" aria-pressed={on} aria-label={on ? `取消选择《${pick.title}》` : `选《${pick.title}》`}
              onClick={() => onToggle(pick)}>{on ? CheckIco : PlusIco}</button>
    </div>
    <Collapse open={open}>{mounted ? <ReserveAlbumDetail pick={pick} facts={facts}/> : null}</Collapse>
  </li>;
}
