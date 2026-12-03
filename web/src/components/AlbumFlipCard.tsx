// 展示灯箱里的专辑：正面是封面，轻点翻到封底（CD 内页纸 / 黑胶封套背面）。
// 黑胶在封套后面垫一张唱片：放大落定后（discOut）从右侧滑出，卡片同时左移让两者整体居中；翻面、换张、关闭时收回。
import {useRef} from 'react';
import type {CSSProperties, PointerEvent} from 'react';
import type {AlbumRecord} from '../types';
import {recordMedium} from '../core/medium';
import {GalleryArtwork} from './GalleryMedia';
import {AlbumBackCover} from './AlbumBackCover';
import {useCoverAspect} from './useCoverAspect';

export function AlbumFlipCard({record, flipped, liked, collectedAt, discOut = false, onFlip}: {
  record: AlbumRecord; flipped: boolean; liked: boolean; collectedAt?: string;
  /** 黑胶唱片是否滑出：灯箱在放大落定后打开，翻面时这里自动收回 */
  discOut?: boolean;
  onFlip(): void;
}) {
  const card = useRef<HTMLDivElement>(null);
  const aspect = useCoverAspect(record.cover);   // 卡片按封面真实比例排版，封面填满、无灰边
  const vinyl = recordMedium(record.releaseInfo) === 'vinyl';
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
  const style: Record<string, string | number> = {'--cover-ratio': aspect};
  if (vinyl && record.cover) style['--label-url'] = `url(${JSON.stringify(record.cover)})`;
  return <div ref={card}
      className={'album-flip-card' + (flipped ? ' is-flipped' : '') + (liked ? ' is-liked' : '')
        + (vinyl ? ' is-vinyl' : '') + (vinyl && discOut && !flipped ? ' is-disc-out' : '')}
      style={style as CSSProperties}
      onPointerMove={move} onPointerLeave={reset}>
    {vinyl ? <span className="album-flip-disc" aria-hidden="true"><span className="album-flip-disc-hole"/></span> : null}
    <button className="album-flip-rotor" type="button"
      aria-label={flipped ? '翻回专辑封面' : '翻到专辑封底'} aria-pressed={flipped}
      title={flipped ? '翻回封面' : '翻到封底'}
      onClick={onFlip}>
      <span className="album-flip-face album-flip-front" aria-hidden={flipped}>
        <GalleryArtwork record={record} focused/>
      </span>
      <span className="album-flip-face album-flip-back" aria-hidden={!flipped}>
        <AlbumBackCover record={record} liked={liked} collectedAt={collectedAt}/>
      </span>
    </button>
  </div>;
}
