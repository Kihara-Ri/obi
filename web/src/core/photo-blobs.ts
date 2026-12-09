// 实物照片原图只下一次：详情页缩略图、「保存实物照片」预取、灯箱 / 长按保存共用同一份下载（按带版本号的地址）。
// 原先缩略图 <img> 与预取 fetch 同时请求同一地址，iOS 不合并，每张原图下两遍，手机上把连接占满，
// 紧接着点「确认上架」等写操作要排在后面转很久（2026-12-09 用户）。最近 40 张留在内存里，更早的释放。
const LIMIT = 40;
const blobs = new Map<string, Promise<Blob>>();
const objectUrls = new Map<string, Promise<string>>();
const sources = new Map<string, string>();   // blob: 地址 → 原地址（保存时据此起文件名）

function remember<T>(map: Map<string, T>, key: string, value: T, evict?: (old: T) => void) {
  map.delete(key); map.set(key, value);
  for (const [old, entry] of map) {
    if (map.size <= LIMIT) break;
    map.delete(old); evict?.(entry);
  }
}
const release = (p: Promise<string>) => void p.then(u => { sources.delete(u); URL.revokeObjectURL(u); }, () => {});

/** 原图 Blob；同一地址进行中的和已下好的都复用 */
export function photoBlob(url: string): Promise<Blob> {
  const hit = blobs.get(url);
  if (hit) { remember(blobs, url, hit); return hit; }
  const p = fetch(url, {credentials: 'same-origin'}).then(r => {
    if (!r.ok) throw Object.assign(new Error('照片读取失败'), {status: r.status});
    return r.blob();
  });
  p.catch(() => blobs.delete(url));
  remember(blobs, url, p);
  return p;
}

/** 给 <img> 用的本地地址（与 photoBlob 同一份数据） */
export function photoObjectUrl(url: string): Promise<string> {
  const hit = objectUrls.get(url);
  if (hit) return hit;
  const p = photoBlob(url).then(b => { const u = URL.createObjectURL(b); sources.set(u, url); return u; });
  p.catch(() => objectUrls.delete(url));
  remember(objectUrls, url, p, release);
  return p;
}

/** blob: 地址对应的原地址；不是本模块给的原样返回 */
export const photoSource = (src: string) => sources.get(src) ?? src;
