// 自动整理：要找的专辑按艺人排在一起（core/reservations 的 byArtist）。同一位艺人有两张以上时，组前一行艺人标头
// （人像图标 · 艺人名 · 张数），组内各行不再重复写艺人。标头随张数到 2 / 回到 1 用 Collapse 展开、收起。
// 只排显示顺序，存的顺序不变；客户卡片、想要清单、新委托已选、编辑委托的每张定金都用它。
import type {ReactNode} from 'react';
import {byArtist} from '../core/reservations';
import {Collapse} from '../components/ui/Collapse/Collapse';
import {PersonIco} from '../components/icons';

export function ArtistGroups<T extends {artist: string}>({items, row}: {
  items: T[];
  /** grouped：这张在多张的艺人组里，说明行可省掉艺人 */
  row: (item: T, grouped: boolean) => ReactNode;
}) {
  return <>{byArtist(items).map((g, i) => {
    const grouped = g.items.length > 1;
    return [
      <li key={`group:${g.artist || i}`} className="reserve-group-head" aria-hidden={grouped ? undefined : true}>
        <Collapse open={grouped}><span className="reserve-group-label">{PersonIco}<span>{g.artist}</span><b>{g.items.length}</b></span></Collapse>
      </li>,
      ...g.items.map(item => row(item, grouped)),
    ];
  })}</>;
}
