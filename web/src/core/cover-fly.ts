// 封面飞行：从库存卡片 / 列表行的封面飞进详情抽屉（打开），关闭时飞回原处。
// 来源按 key 找（2026-12-08 用户：委托、售出中等点开也要和库存一样飞进去）：库存卡片 .card[data-id]、
// 售出中 / 交易记录 / 海外在途里的专辑行 .album-summary[data-id]，以及任何标了 data-fly 的元素（委托 / 想要的条目、查询页的库里已有）。
// 抽屉自己在做滑入 / 滑出，所以用一张 fixed 的克隆图承担飞行，目标位置按抽屉动画终点量，不被滑动中的位移带偏。
// 找不到来源（从艺人页等进入、来源不在屏幕上）或开了减少动态效果就什么都不做。
const OPEN_MS = 480;
const CLOSE_MS = 340;
const EASE = 'cubic-bezier(.2,.8,.3,1)';

export function reducedMotion(): boolean {
  try { return matchMedia('(prefers-reduced-motion: reduce)').matches; } catch { return true; }
}

/** 页面（抽屉之外）里这个 key 的封面；需要在视口内才算。data-fly 标在外层时取里面的 .cover，没有就用它自己 */
export function originCover(key: string): HTMLElement | null {
  const k = CSS.escape(key);
  for (const hit of document.querySelectorAll<HTMLElement>(`.card[data-id="${k}"] .cover,.album-summary[data-id="${k}"] .cover,[data-fly="${k}"]`)) {
    if (hit.closest('#panel')) continue;
    const el = hit.dataset.fly !== undefined ? hit.querySelector<HTMLElement>('.cover') ?? hit : hit;
    const r = el.getBoundingClientRect();
    if (r.width > 0 && r.bottom > 0 && r.top < window.innerHeight) return el;
  }
  return null;
}

/** 元素在其所在抽屉动画「播完」时的位置（滑入中的当前位移不算） */
export function finalRect(el: HTMLElement): DOMRect {
  const anims = (el.closest('.drawer') ?? el).getAnimations();
  const saved = anims.map(a => a.currentTime);
  anims.forEach(a => { a.currentTime = Number(a.effect?.getComputedTiming().endTime ?? 0); });
  const rect = el.getBoundingClientRect();
  anims.forEach((a, i) => { a.currentTime = saved[i]; });
  return rect;
}

function fly(src: HTMLImageElement, from: DOMRect, to: DOMRect, ms: number, radius: string): Promise<void> {
  const clone = document.createElement('img');
  clone.src = src.currentSrc || src.src;
  clone.alt = '';
  clone.dataset.noReveal = '';
  clone.setAttribute('aria-hidden', 'true');
  Object.assign(clone.style, {
    position: 'fixed', left: `${to.left}px`, top: `${to.top}px`, width: `${to.width}px`, height: `${to.height}px`,
    objectFit: 'cover', borderRadius: radius, zIndex: '3000', pointerEvents: 'none', transformOrigin: '0 0',
    boxShadow: 'var(--shadow)',
  });
  document.body.appendChild(clone);
  const dx = from.left - to.left;
  const dy = from.top - to.top;
  const a = clone.animate([
    {transform: `translate(${dx}px,${dy}px) scale(${from.width / to.width},${from.height / to.height})`},
    {transform: 'none'},
  ], {duration: ms, easing: EASE});
  return a.finished.then(() => undefined, () => undefined).then(() => clone.remove());
}

/** 打开：来源封面 → 详情大图（大图在飞行结束前隐藏） */
export function flyIn(id: string, big: HTMLElement) {
  const img = big.querySelector<HTMLImageElement>('img');
  const origin = originCover(id);
  if (!img || !origin || reducedMotion()) return;
  const from = origin.getBoundingClientRect();
  const to = finalRect(big);
  big.style.visibility = 'hidden';
  fly(img, from, to, OPEN_MS, getComputedStyle(big).borderRadius).then(() => { big.style.visibility = ''; });
}

/** 关闭：详情大图 → 来源封面（来源已不在屏幕上则不飞） */
export function flyOut(id: string, big: HTMLElement) {
  const img = big.querySelector<HTMLImageElement>('img');
  const origin = originCover(id);
  if (!img || !origin || reducedMotion() || getComputedStyle(big).visibility === 'hidden') return;
  const from = big.getBoundingClientRect();
  if (from.width <= 0) return;
  big.style.visibility = 'hidden';
  fly(img, from, origin.getBoundingClientRect(), CLOSE_MS, getComputedStyle(big).borderRadius);
}
