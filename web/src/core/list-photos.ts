// 导出清单的实物照片（2026-12-08 用户：有照片的放进去，看得清但不占太多纵向空间）。
// 原图动辄几 MB，读进来立即缩成 PHOTO_PX 高（足够放大细看）压成 JPEG 存着，原图随即丢掉；这份 JPEG 原样作为高清图叠进 PDF
// （见 pdf-pages 的 images），整页图上不再画它。只有蒙了「+N」的那张要画进整页图，画到哪页才解码（openThumbs），那页装订完就释放（closeThumbs），
// 几百张也不撑爆手机内存。
// 同时最多读 4 张。读不到的照片跳过，不影响导出。

export interface Thumb {blob: Blob; width: number; height: number; bitmap?: ImageBitmap}

function shrink(src: string, height: number): Promise<Thumb | null> {
  return new Promise(resolve => {
    const img = new Image();
    img.onload = () => {
      const h = Math.min(height, img.naturalHeight), w = Math.max(1, Math.round(img.naturalWidth * h / img.naturalHeight));
      const c = document.createElement('canvas');
      c.width = w; c.height = h;
      c.getContext('2d')!.drawImage(img, 0, 0, w, h);
      c.toBlob(blob => { c.width = c.height = 0; resolve(blob ? {blob, width: w, height: h} : null); }, 'image/jpeg', 0.85);
    };
    img.onerror = () => resolve(null);
    img.src = src;
  });
}

/** 读入全部照片并缩成高 height 像素的小图；onProgress 报告已读张数 / 总数 */
export async function loadThumbs(urls: string[], height: number, onProgress?: (done: number, total: number) => void) {
  const out = new Map<string, Thumb | null>();
  const queue = [...new Set(urls)], total = queue.length;
  let done = 0;
  const worker = async () => {
    for (let url = queue.shift(); url !== undefined; url = queue.shift()) {
      out.set(url, await shrink(url, height));
      onProgress?.(++done, total);
    }
  };
  await Promise.all(Array.from({length: 4}, worker));
  return out;
}

/** 画这一行之前解码它的照片 */
export const openThumbs = (list: Thumb[]) => Promise.all(list.map(async t => { t.bitmap ??= await createImageBitmap(t.blob); }));
/** 原样作为高清图叠进 PDF 的字节 */
export const thumbJpeg = async (t: Thumb) => ({jpeg: new Uint8Array(await t.blob.arrayBuffer()), width: t.width, height: t.height});
/** 一页装订完释放这一页解码过的照片 */
export function closeThumbs(list: Iterable<Thumb>) {
  for (const t of list) { t.bitmap?.close(); t.bitmap = undefined; }
}

export const STRIP = 56, STRIP_GAP = 4, PHOTO_PX = 640;

/** 一张照片放在哪：box 显示框，place 图片铺放（第一张全景压到整行宽时比框宽，两边被裁掉），masked 是蒙了「+N」的那张 */
export interface StripTile {t: Thumb; box: [number, number, number, number]; place: [number, number, number, number]; masked: boolean}

/** 一条等高照片（保持比例不裁）的排法；放不下的在最后一张上蒙一层写「+N」 */
export function layStrip(photos: Thumb[], left: number, right: number, top: number): StripTile[] {
  const out: StripTile[] = [];
  let x = left;
  for (const t of photos) {
    const full = t.width / t.height * STRIP;
    let w = full;
    if (x + w > right) { if (out.length) break; w = right - x; }   // 第一张就太宽（全景）时压到整行宽
    out.push({t, box: [x, top, w, STRIP], place: [x - (full - w) / 2, top, full, STRIP], masked: false});
    x += w + STRIP_GAP;
  }
  if (out.length < photos.length) out[out.length - 1].masked = true;
  return out;
}

/** 把蒙了「+N」的那张画进整页图（其余的作为高清图叠进 PDF）；rest 是还有几张 */
export function drawMasked(ctx: CanvasRenderingContext2D, tile: StripTile, rest: number, ink: {ink: string; paper: string}, font: string) {
  const [x, top, w] = tile.box, [px, , pw] = tile.place;
  ctx.save(); ctx.beginPath(); ctx.roundRect(x, top, w, STRIP, 4); ctx.clip();
  if (tile.t.bitmap) ctx.drawImage(tile.t.bitmap, px, top, pw, STRIP);
  ctx.globalAlpha = 0.55; ctx.fillStyle = ink.ink; ctx.fillRect(x, top, w, STRIP); ctx.restore();
  ctx.font = font; ctx.fillStyle = ink.paper; ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
  ctx.fillText(`+${rest}`, x + w / 2, top + STRIP / 2); ctx.textAlign = 'left'; ctx.textBaseline = 'alphabetic';
}
