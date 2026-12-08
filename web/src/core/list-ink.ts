// 导出清单画页用的颜色与封面（从 list-canvas 拆出）：颜色取 tokens.css 里固定浅色的 --print-*（纸面不随深色主题变）；
// 外站封面以 crossOrigin=anonymous 加载，读不到就返回 null，由画页那边画首字占位，不污染画布。
import type {Tone} from './price-list';
import type {Jpeg} from './pdf-pages';

export interface Ink {paper: string; ink: string; muted: string; faint: string; line: string; wash: string; accent: string; font: string;
  tone: Record<Tone, [string, string]>}

export function inkOf(): Ink {
  const css = getComputedStyle(document.documentElement), v = (n: string) => css.getPropertyValue('--' + n).trim();
  return {paper: v('print-paper'), ink: v('print-ink'), muted: v('print-muted'), faint: v('print-faint'), line: v('print-line'),
    wash: v('print-wash'), accent: v('print-accent'), font: v('font') || 'sans-serif',
    tone: {ready: [v('print-ready'), v('print-ready-wash')], wait: [v('print-wait'), v('print-wait-wash')], far: [v('print-far'), v('print-far-wash')]}};
}

export function loadCover(src: string): Promise<HTMLImageElement | null> {
  if (!src) return Promise.resolve(null);
  return new Promise(resolve => {
    const img = new Image();
    if (new URL(src, location.href).origin !== location.origin) img.crossOrigin = 'anonymous';   // 外站封面要 CORS，否则画布被污染导不出
    img.onload = () => resolve(img); img.onerror = () => resolve(null);
    img.src = src;
  });
}

/** 把一段文字按宽度折成最多 max 行：拉丁文尽量在空格处断，最后一行放不下补「…」 */
export function wrapLines(text: string, width: number, measure: (t: string) => number, max = 2): string[] {
  const out: string[] = [];
  let rest = text.trim();
  while (rest && out.length < max - 1 && measure(rest) > width) {
    let n = rest.length;
    while (n > 1 && measure(rest.slice(0, n)) > width) n--;
    const space = rest.lastIndexOf(' ', n);
    const cut = space > n / 2 ? space : n;
    out.push(rest.slice(0, cut).trimEnd()); rest = rest.slice(cut).trimStart();
  }
  if (!rest) return out;
  if (measure(rest) <= width) return [...out, rest];
  let t = rest;
  while (t && measure(t + '…') > width) t = t.slice(0, -1);
  return [...out, t.trimEnd() + '…'];
}

/** 封面居中裁成正方形，最多 px 见方，压成 JPEG 叠进 PDF */
export function squareJpeg(img: HTMLImageElement, px: number): Promise<Jpeg> {
  const side = Math.min(img.naturalWidth, img.naturalHeight), size = Math.min(side, px);
  const c = document.createElement('canvas');
  c.width = c.height = size;
  c.getContext('2d')!.drawImage(img, (img.naturalWidth - side) / 2, (img.naturalHeight - side) / 2, side, side, 0, 0, size, size);
  return new Promise((resolve, reject) => c.toBlob(async b => {
    c.width = c.height = 0;
    if (!b) { reject(new Error('封面生成失败')); return; }
    resolve({jpeg: new Uint8Array(await b.arrayBuffer()), width: size, height: size});
  }, 'image/jpeg', 0.88));
}
