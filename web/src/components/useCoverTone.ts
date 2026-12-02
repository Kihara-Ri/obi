// 取封面配色（core/cover-tone.ts）：把封面缩到 32×32 读像素，按地址缓存。
// 跨域封面服务器不给读像素时（canvas 被污染）返回 null，侧标用默认配色；还在读取时返回 undefined。
import {useEffect, useState} from 'react';
import {coverTone, type CoverTone} from '../core/cover-tone';

const cache = new Map<string, CoverTone | null>();

function sample(image: HTMLImageElement): CoverTone | null {
  try {
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = 32;
    const context = canvas.getContext('2d', {willReadFrequently: true});
    if (!context) return null;
    context.drawImage(image, 0, 0, 32, 32);
    return coverTone(context.getImageData(0, 0, 32, 32).data);
  } catch { return null; }
}

export function useCoverTone(src: string | undefined): CoverTone | null | undefined {
  const [tone, setTone] = useState<CoverTone | null | undefined>(() => src ? cache.get(src) : null);
  useEffect(() => {
    if (!src) { setTone(null); return; }
    if (cache.has(src)) { setTone(cache.get(src) ?? null); return; }
    setTone(undefined);
    let cancelled = false;
    const image = new Image();
    if (new URL(src, location.href).origin !== location.origin) image.crossOrigin = 'anonymous';
    image.onload = () => { cache.set(src, sample(image)); if (!cancelled) setTone(cache.get(src) ?? null); };
    image.onerror = () => { cache.set(src, null); if (!cancelled) setTone(null); };
    image.src = src;
    return () => { cancelled = true; image.onload = image.onerror = null; };
  }, [src]);
  return tone;
}

/** 给侧标 / 色块用的 CSS 变量；没有配色时不设，样式回落到默认 token。 */
export function toneVars(tone: CoverTone | null | undefined): Record<string, string> | undefined {
  return tone ? {'--obi-band': tone.band, '--obi-band-deep': tone.bandDeep, '--obi-on-band': tone.onBand,
    '--obi-paper': tone.paper, '--obi-ink': tone.ink} : undefined;
}
