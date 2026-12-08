// 导出清单的实物照片（2026-12-08 用户：有照片的放进去，看得清但不占太多纵向空间）。
// 原图动辄几 MB，读进来立即缩成清单里那一条的高度（×画布倍数）存成小画布，原图随即丢掉，几百张也不撑爆内存；
// 同时最多读 4 张。读不到的照片跳过，不影响导出。

export type Thumb = HTMLCanvasElement;

function shrink(src: string, height: number): Promise<Thumb | null> {
  return new Promise(resolve => {
    const img = new Image();
    img.onload = () => {
      const h = Math.min(height, img.naturalHeight), w = Math.max(1, Math.round(img.naturalWidth * h / img.naturalHeight));
      const c = document.createElement('canvas');
      c.width = w; c.height = h;
      c.getContext('2d')!.drawImage(img, 0, 0, w, h);
      resolve(c);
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
