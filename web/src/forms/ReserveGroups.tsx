// 自动整理：要找的专辑按艺人排在一起（core/reservations 的 byArtist）。列表不止一张时，每位艺人组前一行标头
// （人像图标 · 艺人名，两张以上再加张数徽标），组内各行不再重复写艺人；没写艺人的几张归到最后一组「未写艺人」，
// 免得看着像属于上一位艺人。列表只有一张时不加标头。
// 标头随列表到 2 张 / 回到 1 张用 Collapse 展开、收起。（2026-12-07：只一张的艺人也分开，用户反馈看不出按艺人分了）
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
  const many = items.length > 1;
  const all = byArtist(items), blank = all.filter(g => !g.artist).flatMap(g => g.items);
  const groups = many && blank.length ? [...all.filter(g => g.artist), {artist: '', items: blank}] : all;
  return <>{groups.map((g, i) => {
    const grouped = many;
    return [
      <li key={g.artist ? `group:${g.artist}` : many ? 'group:~none' : `group:~${i}`} className="reserve-group-head" aria-hidden={grouped ? undefined : true}>
        <Collapse open={grouped}><span className="reserve-group-label">{PersonIco}<span>{g.artist || '未写艺人'}</span>{g.items.length > 1 ? <b>{g.items.length}</b> : null}</span></Collapse>
      </li>,
      ...g.items.map(item => row(item, grouped)),
    ];
  })}</>;
}
