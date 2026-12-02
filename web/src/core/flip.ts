// FLIP：布局瞬间换位时（如桌面作品网格里点开的作品改占整行），先记下各元素的旧位置，
// 换位后用 Web Animations 把它们从旧位置平移回新位置；指定的那个元素还从旧尺寸裁切展开到新尺寸，变窄的元素宽度从旧值收到新值。
// 时长、缓动读 tokens（--dur-slow / --ease-out）；开了减少动态效果就什么都不做。
export type Rects = Map<Element, DOMRect>;

const FLIP_ID = 'flip';

function reduced(): boolean {
  try { return matchMedia('(prefers-reduced-motion: reduce)').matches; } catch { return true; }
}

/** 读时长 token（如 ".28s" / "280ms"），读不到用 fallback 毫秒 */
export function durationToken(name: string, fallback: number): number {
  const raw = getComputedStyle(document.documentElement).getPropertyValue(name).trim();
  const n = parseFloat(raw);
  if (!Number.isFinite(n)) return fallback;
  return raw.endsWith('ms') ? n : n * 1000;
}

export function easingToken(name: string, fallback = 'ease-out'): string {
  return getComputedStyle(document.documentElement).getPropertyValue(name).trim() || fallback;
}

/** 记下元素当前的视觉位置（含正在播的 FLIP 位移，连点时从当前画面接着走） */
export function captureRects(els: Iterable<Element>): Rects {
  const out: Rects = new Map();
  for (const el of els) out.set(el, el.getBoundingClientRect());
  return out;
}

/** 布局已更新后调用：位置变了的元素从旧位置平移回来；grow 元素另从旧尺寸裁切展开。 */
export function playFlip(before: Rects, grow?: Element | null): void {
  if (reduced() || !before.size) return;
  const duration = durationToken('--dur-slow', 280);
  const easing = easingToken('--ease-out');
  before.forEach((old, el) => {
    if (!el.isConnected) return;
    el.getAnimations().forEach(a => { if (a.id === FLIP_ID) a.cancel(); });
    const now = el.getBoundingClientRect();
    const dx = Math.round(old.left - now.left);
    const dy = Math.round(old.top - now.top);
    const growing = el === grow && (now.width > old.width || now.height > old.height);
    const shrinking = now.width < old.width - 1;
    if (!dx && !dy && !growing && !shrinking) return;
    const from: Keyframe = {transform: `translate(${dx}px, ${dy}px)`};
    const to: Keyframe = {transform: 'none'};
    if (growing) {
      const r = getComputedStyle(el).borderRadius;
      from.clipPath = `inset(0 ${Math.max(0, now.width - old.width)}px ${Math.max(0, now.height - old.height)}px 0 round ${r})`;
      to.clipPath = `inset(0 0 0 0 round ${r})`;
    }
    if (shrinking) {
      // 变窄的元素（如收起后回到网格一格）宽度从旧值收到新值，期间盖在邻居上面
      Object.assign(from, {width: `${old.width}px`, zIndex: 1});
      Object.assign(to, {width: `${now.width}px`, zIndex: 1});
    }
    el.animate([from, to], {duration, easing, id: FLIP_ID});
  });
}
