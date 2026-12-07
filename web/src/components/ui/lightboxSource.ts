// 灯箱的打开来源：从一次点击的目标判断是否点在可放大的图片上，并给出同组连续翻看的图片列表。
// 实物照片（.photo-thumb / .photo-strip）按所在照片容器分组；专辑封面（.cover-zoom，找专辑的搜索结果）
// 按所在列表 .cover-zoom-group 分组，data-full 给出大图地址（列表里的小图可能还没读到或是更小的尺寸）。
const TRIGGER = '.photo-thumb img,.photo-strip a,.cover-zoom img';
const PHOTO_GROUP = '.photo-thumbs,.batch-photos,.photo-strip,.import-photo-line';

export interface LightboxSource {
  /** 被点的那张缩略图 */
  img: HTMLImageElement;
  /** 同组逐张的缩略图（开合动画按它们定位）与大图地址，一一对应 */
  thumbs: HTMLImageElement[];
  list: string[];
  index: number;
  /** 点的是链接（.photo-strip a）：调用方需阻止默认跳转 */
  isLink: boolean;
}

export function lightboxSource(target: HTMLElement): LightboxSource | null {
  const hit = target.closest?.(TRIGGER) as HTMLElement | null;
  if (!hit) return null;
  const isLink = hit.tagName === 'A';
  const img = (isLink ? hit.querySelector('img') : hit) as HTMLImageElement | null;
  if (!img) return null;
  const cover = hit.matches('.cover-zoom img');
  const box = hit.closest(cover ? '.cover-zoom-group' : PHOTO_GROUP);
  const thumbs = box ? Array.from(box.querySelectorAll<HTMLImageElement>(cover ? '.cover-zoom img' : 'img')) : [img];
  const list = thumbs.map(el => el.dataset.full || el.currentSrc || el.src);
  return {img, thumbs, list: list.length ? list : [img.currentSrc || img.src], index: Math.max(0, thumbs.indexOf(img)), isLink};
}
