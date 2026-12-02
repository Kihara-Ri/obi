// 「未核对」标记：这张副本还没绑定发行版（core/lookup 的 releasePending）。
// 常驻渲染，靠 is-on 做宽度 0fr ↔ 1fr + 淡入淡出：核对完成后平滑收起，旁边的内容顺势回位（AGENTS.md 红线 6）。
// 虚线框与艺人页「? 待确认」同一套视觉：虚线 = 还没确认。
import {releasePending} from '../../core/lookup';
import type {AlbumRecord} from '../../types';
import './UnverifiedTag.css';

export function UnverifiedTag({r}: {r: AlbumRecord}) {
  const on = releasePending(r);
  return <span className={`unverified-slot${on ? ' is-on' : ''}`} aria-hidden={!on}>
    <span className="unverified-inner"><span className="unverified-tag" title="还没有核对发行版">未核对</span></span>
  </span>;
}
