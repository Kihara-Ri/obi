// 预定条目表单的头部：一张专辑只出现一次。待找时显示要找的专辑（搜到的封面、艺人 · 年份）；
// 已找到 / 已入手 / 已交付时直接换成库里那一份（封面、艺人、版本标签、成本），不再重复写一遍要找的信息。
// 状态用小标签（图标 + 两个字），不写说明句；搜到的专辑在待找时带「到手扫码」小标签，提示版本买到后再定。
// 封面从委托 / 想要列表里的那一行飞进来，关闭时飞回（useCoverFly，key = item:条目 id）。
// 去各平台找货（2026-12-08 用户）：专辑名、艺人旁各有复制钮；下面一整行「艺人 专辑名 CD」一点即复制，按钮上就写着要复制的字。
import {useEffect, useRef, useState} from 'react';
import type {ReserveItem} from '../core/reservations';
import type {AlbumRecord} from '../types';
import {labelTags} from '../types';
import {yuan} from '../core/format';
import {Cover} from '../components/Cover';
import {CopyButton} from '../components/CopyButton';
import {useCoverFly} from '../components/useCoverFly';
import {BarcodeIco, CheckIco, CopyIco, SearchIco} from '../components/icons';
import {copyText} from '../core/clipboard';
import {useApp} from '../state/AppContext';
import {ReserveCover} from './ReserveAlbumSearch';

export function ReserveItemHead({item, rec, mine, showCost}: {
  item: ReserveItem; rec?: AlbumRecord; mine: boolean; showCost: boolean;
}) {
  const state = item.status === 'delivered' ? '已交付' : item.status === 'found' ? (mine ? '已入手' : '已找到') : (mine ? '想要' : '待找');
  const tags = rec ? labelTags(rec) : [];
  const title = rec?.title || item.title || item.artist;
  const artist = rec ? rec.artist : item.title ? item.artist : '';
  const year = rec ? '' : item.year;
  const query = [rec?.artist ?? item.artist, rec?.title ?? item.title, 'CD'].filter(Boolean).join(' ');
  const cover = useRef<HTMLSpanElement>(null);
  useCoverFly(`item:${item.id}`, cover);
  return <><div className={`reserve-item-head is-${item.status}`}>
    <span className="reserve-head-cover" ref={cover}>
      {rec ? <Cover r={rec}/> : <ReserveCover item={item} className="reserve-cover reserve-head-fill"/>}
    </span>
    <span className="reserve-head-text">
      <span className="reserve-head-line"><strong>{title}</strong>{title ? <CopyButton text={title} label="复制专辑名"/> : null}</span>
      {artist || year ? <span className="reserve-head-line"><small>{artist}{artist && year ? ' · ' : ''}{year}</small>
        {artist ? <CopyButton text={artist} label="复制艺人"/> : null}</span> : null}
      <span className="reserve-badges">
        <b className={`reserve-badge reserve-state is-${item.status}`}>{item.status === 'wanted' ? SearchIco : CheckIco}{state}</b>
        {tags.map(t => <b key={t} className="reserve-badge">{t}</b>)}
        {rec && showCost ? <b className="reserve-badge is-money" aria-label={rec.cost === null ? '成本待补' : `成本 ${yuan(rec.cost)}`}>
          {rec.cost === null ? '成本待补' : yuan(rec.cost)}</b> : null}
        {!rec && item.status === 'wanted' && item.albumId
          ? <b className="reserve-badge is-unset" aria-label="版本等买到后扫条码确定">{BarcodeIco}到手扫码</b> : null}
      </span>
    </span>
  </div>
  {title ? <CopyQuery text={query}/> : null}</>;
}

/** 「艺人 专辑名 CD」整行复制：点了图标变对勾、写「已复制」，1.6 秒后复原 */
function CopyQuery({text}: {text: string}) {
  const app = useApp();
  const [done, setDone] = useState(false);
  const timer = useRef(0);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  const copy = async () => {
    if (!await copyText(text)) { app.toast('复制失败，请长按文字手动复制', 'warn'); return; }
    setDone(true);
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setDone(false), 1600);
  };
  return <button type="button" className={`reserve-copy-query${done ? ' is-done' : ''}`} onClick={() => void copy()}
                 aria-label={`复制检索词：${text}`}>
    <span className="reserve-copy-text">{text}</span>
    <span className="reserve-copy-act">{done ? CheckIco : CopyIco}{done ? '已复制' : '复制'}</span>
  </button>;
}
