// 展示灯箱 2D 专辑卡下方的说明：「艺人 · 年份」，下面一张四格规格签（地区 / 侧标 / 包装 / 编号），以及翻面提示。
// 四格始终都在、空值写「—」，切换专辑时版面不跳。编号格在未核对时是唯一能点的地方：
// 交给 GalleryFocus 带这张去查询页核对（和详情页同一流程）。样式见同目录 GalleryFocusCaption.css。
import type {CSSProperties, ReactNode} from 'react';
import type {AlbumRecord} from '../types';
import {albumBackFacts, albumCatalog, albumYear} from '../core/album-back';
import {displayRegion} from '../core/release-metadata';
import {toneVars, useCoverTone} from './useCoverTone';
import './GalleryFocusCaption.css';

function obiValue(obi: string | undefined, swatch?: CSSProperties): ReactNode {
  if (obi === '带侧标') return <><i className="gallery-focus-swatch" aria-hidden="true" style={swatch}/>有</>;
  return obi === '无侧标' ? '无' : '—';
}

export function GalleryFocusCaption({record, flipped, onVerify}: {
  record: AlbumRecord; flipped: boolean; onVerify(): void;
}) {
  const sub = [record.artist, albumYear(record)].filter(Boolean).join(' · ');
  const {pending, physical} = albumBackFacts(record);
  const code = albumCatalog(record);
  const tone = useCoverTone(record.cover);   // 色块和封面上的侧标同一套配色
  const cells: [string, ReactNode][] = [
    ['地区', displayRegion(record.releaseInfo?.country, record.pressing, record.releaseInfo?.regionCandidates) || '—'],
    ['侧标', obiValue(record.obi?.trim(), toneVars(tone) as CSSProperties | undefined)],
    ['包装', physical.split(' · ')[1] || '—'],
    ['编号', pending
      ? <button type="button" className="gallery-focus-verify" title="去查询页核对这张的发行版"
          onClick={event => {event.stopPropagation(); onVerify();}}>未核对 ›</button>
      : <span className="gallery-focus-code">{code || '—'}</span>],
  ];
  return <div className="gallery-focus-caption">
    {sub ? <p className="gallery-focus-sub">{sub}</p> : null}
    <dl className="gallery-focus-spec">
      {cells.map(([label, value]) => <div key={label}><dt>{label}</dt><dd>{value}</dd></div>)}
    </dl>
    <p className="gallery-focus-hint" aria-hidden="true">
      <span className={flipped ? '' : 'is-on'}>轻点封面翻到封底</span>
      <span className={flipped ? 'is-on' : ''}>轻点翻回封面</span>
    </p>
  </div>;
}
