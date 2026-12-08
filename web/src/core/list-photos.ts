// 导出清单的实物照片（2026-12-08 用户：有照片的放进去，看得清但不占太多纵向空间）。
// 原图动辄几 MB，读进来立即缩成清单里那一条的高度（×画布倍数）压成小 JPEG 存着，原图随即丢掉；画到哪页才解码（openThumbs），
// 那页装订完就释放（closeThumbs），几百张也不撑爆手机内存（2026-12-08 画布加到 6 倍后，解码好的小图全留着要两百多 MB）。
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
      c.toBlob(blob => { c.width = c.height = 0; resolve(blob ? {blob, width: w, height: h} : null); }, 'image/jpeg', 0.92);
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
/** 一页装订完释放这一页解码过的照片 */
export function closeThumbs(list: Iterable<Thumb>) {
  for (const t of list) { t.bitmap?.close(); t.bitmap = undefined; }
}

export const STRIP = 56, STRIP_GAP = 4;

/** 在 [left, right] 里画一条等高照片（保持比例不裁），放不下的在最后一张上蒙一层写「+N」；返回条高 */
export function drawStrip(ctx: CanvasRenderingContext2D, photos: Thumb[], left: number, right: number, top: number,
  ink: {ink: string; paper: string}, font: string) {
  const clip = (x: number, w: number) => { ctx.beginPath(); ctx.roundRect(x, top, w, STRIP, 4); ctx.clip(); };
  let x = left, shown = 0, lx = left, lw = 0;
  for (const t of photos) {
    let w = t.width / t.height * STRIP;
    if (x + w > right) { if (shown) break; w = right - x; }   // 第一张就太宽（全景）时压到整行宽
    const sw = Math.min(t.width, w / STRIP * t.height);
    ctx.save(); clip(x, w);
    if (t.bitmap) ctx.drawImage(t.bitmap, (t.width - sw) / 2, 0, sw, t.height, x, top, w, STRIP);
    ctx.restore();
    lx = x; lw = w; x += w + STRIP_GAP; shown++;
  }
  if (shown < photos.length) {   // 最后一张蒙一层，写还有几张
    ctx.save(); clip(lx, lw); ctx.globalAlpha = 0.55; ctx.fillStyle = ink.ink; ctx.fillRect(lx, top, lw, STRIP); ctx.restore();
    ctx.font = font; ctx.fillStyle = ink.paper; ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.fillText(`+${photos.length - shown}`, lx + lw / 2, top + STRIP / 2); ctx.textAlign = 'left'; ctx.textBaseline = 'alphabetic';
  }
  return STRIP;
}
