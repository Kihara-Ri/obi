// 封面 / 缩略图 / 价格格：卡片、详情、销售行共用。
import {useState} from 'react';
import type {AlbumRecord} from '../types';
import {fmt, fmtJPY, jpyCost, rmb} from '../core/format';
import {rememberCoverAspect} from '../core/cover-aspect';
import {paidOf} from '../core/purchase';

export function Cover({r, full, eager, onFail}: {
  r: Pick<AlbumRecord, 'cover' | 'title' | 'artist'>;
  full?: string; eager?: boolean; onFail?: () => void;
}) {
  // 封面淡入：载入前透明，露出底色；已在缓存中的图片在挂载时直接标记为就绪，避免闪一下。
  const [ready, setReady] = useState(false);
  if (r.cover) return <img className={ready ? 'cover is-ready' : 'cover'} src={r.cover} alt={`${r.title}封面`}
    loading={eager ? 'eager' : 'lazy'} decoding="async" data-full={full}
    ref={el => { if (el?.complete && el.naturalWidth > 0) setReady(true); }}
    onLoad={e => { rememberCoverAspect(r.cover, e.currentTarget.naturalWidth, e.currentTarget.naturalHeight); setReady(true); }}
    onError={onFail ?? (() => setReady(true))}/>;
  const h = [...r.artist].reduce((a, c) => a + c.charCodeAt(0), 0) % 4;
  return (
    <div className={`cover cover-fallback hue-${h}`} role="img" aria-label={`${r.title}，暂无封面`}>
      <span>{r.title.slice(0, 1)}</span>
    </div>
  );
}

export function Thumb({r}: {r: AlbumRecord}) {
  return <div className="thumb"><Cover r={r}/></div>;
}

export function PriceCell({r}: {r: AlbumRecord}) {
  if (r.price === '') return <span className="p">—</span>;
  const c = jpyCost(r);
  // 显示实付（金额 + 买入运费 − 优惠），与右侧折算同一口径
  const paid = String(paidOf(r.price, r.buyPostage, r.coupon));
  return (
    <>
      <span className="p">
        {r.currency === 'JPY' ? fmtJPY(paid) : fmt(paid)}
        <small>{r.currency === 'JPY' ? '円' : '元'}</small>
      </span>
      {c ? <span className="rmb">{rmb(c)}</span> : null}
    </>
  );
}
