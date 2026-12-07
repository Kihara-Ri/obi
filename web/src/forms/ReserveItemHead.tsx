// 预定条目表单的头部：一张专辑只出现一次。待找时显示要找的专辑（搜到的封面、艺人 · 年份）；
// 已找到 / 已入手 / 已交付时直接换成库里那一份（封面、艺人、版本标签、成本），不再重复写一遍要找的信息。
// 状态用小标签（图标 + 两个字），不写说明句；搜到的专辑在待找时带「到手扫码」小标签，提示版本买到后再定。
import type {ReserveItem} from '../core/reservations';
import type {AlbumRecord} from '../types';
import {labelTags} from '../types';
import {yuan} from '../core/format';
import {Cover} from '../components/Cover';
import {BarcodeIco, CheckIco, SearchIco} from '../components/icons';
import {ReserveCover} from './ReserveAlbumSearch';

export function ReserveItemHead({item, rec, mine, showCost}: {
  item: ReserveItem; rec?: AlbumRecord; mine: boolean; showCost: boolean;
}) {
  const state = item.status === 'delivered' ? '已交付' : item.status === 'found' ? (mine ? '已入手' : '已找到') : (mine ? '想要' : '待找');
  const tags = rec ? labelTags(rec) : [];
  const line = rec ? rec.artist : [item.title ? item.artist : '', item.year].filter(Boolean).join(' · ');
  return <div className={`reserve-item-head is-${item.status}`}>
    {rec ? <span className="reserve-head-cover"><Cover r={rec}/></span>
      : <ReserveCover item={item} className="reserve-cover reserve-head-cover"/>}
    <span className="reserve-head-text">
      <strong>{rec?.title || item.title || item.artist}</strong>
      {line ? <small>{line}</small> : null}
      <span className="reserve-badges">
        <b className={`reserve-badge reserve-state is-${item.status}`}>{item.status === 'wanted' ? SearchIco : CheckIco}{state}</b>
        {tags.map(t => <b key={t} className="reserve-badge">{t}</b>)}
        {rec && showCost ? <b className="reserve-badge is-money" aria-label={rec.cost === null ? '成本待补' : `成本 ${yuan(rec.cost)}`}>
          {rec.cost === null ? '成本待补' : yuan(rec.cost)}</b> : null}
        {!rec && item.status === 'wanted' && item.albumId
          ? <b className="reserve-badge is-unset" aria-label="版本等买到后扫条码确定">{BarcodeIco}到手扫码</b> : null}
      </span>
    </span>
  </div>;
}
