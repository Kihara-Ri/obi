// 展示灯箱里的专辑：正面是封面（明确「带侧标」的副本叠一条侧标），轻点翻到封底内页纸。
import {useRef} from 'react';
import type {CSSProperties, PointerEvent} from 'react';
import type {AlbumRecord} from '../types';
import {drawObi} from '../core/album-back';
import {GalleryArtwork} from './GalleryMedia';
import {AlbumBackCover} from './AlbumBackCover';
import {AlbumObi} from './AlbumObi';
import {useCoverAspect} from './useCoverAspect';

export function AlbumFlipCard({record, flipped, liked, collectedAt, onFlip}: {
  record: AlbumRecord; flipped: boolean; liked: boolean; collectedAt?: string;
  onFlip(): void;
}) {
  const card = useRef<HTMLDivElement>(null);
  const aspect = useCoverAspect(record.cover);   // 卡片按封面真实比例排版，封面填满、无灰边
  const move = (event: PointerEvent<HTMLDivElement>) => {
    if (event.pointerType !== 'mouse' ||
        window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const rect = event.currentTarget.getBoundingClientRect();
    const x = (event.clientX - rect.left) / rect.width - .5;
    const y = (event.clientY - rect.top) / rect.height - .5;
    event.currentTarget.style.setProperty('--card-tilt-x', (-y * 7).toFixed(2) + 'deg');
    event.currentTarget.style.setProperty('--card-tilt-y', (x * 7).toFixed(2) + 'deg');
  };
  const reset = () => {
    card.current?.style.setProperty('--card-tilt-x', '0deg');
    card.current?.style.setProperty('--card-tilt-y', '0deg');
  };
  return <div ref={card}
      className={'album-flip-card' + (flipped ? ' is-flipped' : '') + (liked ? ' is-liked' : '')}
      style={{'--cover-ratio': aspect} as CSSProperties}
      onPointerMove={move} onPointerLeave={reset}>
    <button className="album-flip-rotor" type="button"
      aria-label={flipped ? '翻回专辑封面' : '翻到专辑封底'} aria-pressed={flipped}
      title={flipped ? '翻回封面' : '翻到封底'}
      onClick={onFlip}>
      <span className="album-flip-face album-flip-front" aria-hidden={flipped}>
        <GalleryArtwork record={record} focused/>
        {drawObi(record) ? <AlbumObi record={record}/> : null}
      </span>
      <span className="album-flip-face album-flip-back" aria-hidden={!flipped}>
        <AlbumBackCover record={record} liked={liked} collectedAt={collectedAt}/>
      </span>
    </button>
  </div>;
}
