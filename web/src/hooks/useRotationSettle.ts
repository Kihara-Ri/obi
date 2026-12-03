// 手机转屏过渡（2026-12-02 用户定案）：顶栏、底栏不动，内容区淡入，并保住正在看的那张专辑。
//   1. 平时滚动时记下顶栏下方第一块内容（锚点）及其离顶栏下沿的距离（见 headBottom）；转屏中和刚转完的一小段时间不记。
//   2. 识别到转屏就给 <html> 加 .is-rotating：所有 CSS 过渡暂停（底栏胶囊、换位、展开收起不再乱滑）。
//      系统自身没有转屏动画的设备再加 .rotate-dim 把内容区压暗；iPhone / iPad 系统会先转一张截图，
//      再叠一段压暗淡入，截图转完时内容还半透明、随后才变亮，看起来就是收尾「闪一下」，所以 iOS 不压暗也不淡入。
//   3. 转屏中每次尺寸变化都当场把锚点滚回原距离（不等稳定，否则系统动画结束后会先露出错位、再跳）。
//      尺寸连续 150ms 不再变化（最多等 700ms）视为排版稳定：把锚点滚回原来的距离；非 iOS 再用 WAAPI 把内容区
//      从压暗、略缩（0.985）恢复，时长与缓动读 tokens；减少动态效果时只淡入。每次转屏最多淡入一次。
//   4. 转回竖屏时状态栏的安全区常比 resize 晚到（无事件），由安全区探针（.safe-probe + ResizeObserver）捕获：
//      转屏中到达就顺延收尾；收尾后 1 秒内到达只把锚点补回原位，不再重播淡入。
// 只对触屏生效：桌面拖窗口改尺寸不算转屏。
import {useEffect} from 'react';
import {durationToken, easingToken} from '../core/flip';
import {useRotationLog} from './rotationLog';

const SETTLE_MS = 150;
const MAX_MS = 700;
const GRACE_MS = 1000;
/** 收尾后继续逐帧守位置的时长：iOS 会在 resize 之后异步套用自己的滚动位置，覆盖掉我们补的 */
const HOLD_MS = 500;
const ANCHOR = '[data-id], .album-row, .tl-group, .artist-group, li, article, section';
/** 内容区 = 各页根节点下除顶栏、批量条（fixed）之外的子块；CSS 里 .rotate-dim 的压暗用同一组选择器 */
const CONTENT = '#main .page-layer > * > :not(.page-head):not(.bulkbar):not(.bulk-top)';
const IOS = typeof navigator !== 'undefined'
  && (/iPad|iPhone|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1));

type Anchor = {el: Element; top: number} | null;
const landscape = () => window.innerWidth > window.innerHeight;
const sizeKey = () => `${window.innerWidth}x${window.innerHeight}`;

/** 顶栏下沿（视口坐标）。锚点距离量的是「离顶栏下沿多远」而不是「离屏幕顶多远」：
    主屏幕应用里顶栏随顶部安全区移动（竖屏约 59pt，横屏状态栏隐藏为 0），内容也随之整体移动；
    按屏幕顶量，横屏会把内容往上带出一截（国内 / 海外露出来），回竖屏安全区晚到时再整页跳回（2026-12-02 用户反馈：
    主屏幕应用会跳、浏览器里不会——浏览器的顶部安全区恒为 0）。按顶栏下沿量，安全区变化不需要任何滚动补偿 */
function headBottom(): number {
  return document.querySelector('#main .page-head')?.getBoundingClientRect().bottom ?? 0;
}

function pickAnchor(): Anchor {
  if (window.scrollY < 8) return null;   // 在页顶就留在页顶，浏览器自己会保持 0
  const base = headBottom();
  const y = Math.max(base + 12, 72);
  const blocks = [...document.querySelectorAll(CONTENT)];
  for (const fx of [0.5, 0.25, 0.75]) {
    const hit = document.elementFromPoint(window.innerWidth * fx, y);
    if (!hit?.closest('#main')) continue;
    // 列表行等优先；页顶附近（汇总卡、国内 / 海外分段）不在列表里，退到它所在的内容块，否则页顶稍微滚动过的位置保不住
    const el = hit.closest(ANCHOR) ?? blocks.find(b => b.contains(hit));
    if (el) return {el, top: el.getBoundingClientRect().top - base};
  }
  // 探测点落在两块之间的空隙（如藏在顶栏下的分段与汇总卡之间）：取第一块伸到顶栏下沿以下的内容
  const el = blocks.find(b => b.getBoundingClientRect().bottom > base + 1);
  return el ? {el, top: el.getBoundingClientRect().top - base} : null;
}

/** 把锚点滚回记下的距离（离顶栏下沿） */
function restore(anchor: Anchor) {
  if (!anchor?.el.isConnected) return;
  const shift = anchor.el.getBoundingClientRect().top - headBottom() - anchor.top;
  if (Math.abs(shift) > 1) window.scrollBy(0, shift);
}

function fadeIn(): Animation[] {
  let reduce = true;
  try { reduce = matchMedia('(prefers-reduced-motion: reduce)').matches; } catch { /* 无 matchMedia */ }
  const duration = durationToken('--dur-slow', 320);
  const easing = easingToken('--ease-out');
  const frames: Keyframe[] = reduce
    ? [{opacity: 0.5}, {opacity: 1}]
    : [{opacity: 0.5, transform: 'scale(.985)', transformOrigin: '50% 0'}, {opacity: 1, transform: 'none', transformOrigin: '50% 0'}];
  return [...document.querySelectorAll<HTMLElement>(CONTENT)]
    .filter(el => getComputedStyle(el).position !== 'fixed')
    .map(el => el.animate(frames, {duration, easing}));
}

export function useRotationSettle() {
  const {rotLog, rotLogOn, toggleRotLog} = useRotationLog();
  useEffect(() => {
    let coarse: MediaQueryList;
    try { coarse = matchMedia('(pointer:coarse)'); } catch { return; }
    const root = document.documentElement;
    let anchor: Anchor = null, size = sizeKey(), wide = landscape();
    let rotating = false, frame = 0, settle = 0, cap = 0, graceUntil = 0;
    let fading: Animation[] = [], ownY = -1, loop = 0, holdUntil = 0;
    /** 滚回锚点，并记下这是自己滚到的位置 */
    const put = () => { restore(anchor); ownY = window.scrollY; };
    /** 日志现场：顶栏下沿、锚点当前离顶栏下沿 / 应在的距离（只在日志开启时计算） */
    const here = () => {
      if (!rotLogOn()) return '';
      const h = headBottom();
      return `h${Math.round(h)} a${anchor?.el.isConnected ? Math.round(anchor.el.getBoundingClientRect().top - h) : '-'}/${anchor ? Math.round(anchor.top) : '-'}`;
    };
    /** 日志开启时：从转屏开始到收尾后 2 秒逐帧记录，看清守位置结束后还有没有别的移动 */
    let watch = 0, watchUntil = 0;
    const watchFrames = () => {
      if (!rotLogOn()) return;
      watchUntil = performance.now() + 2600;
      const f = () => { rotLog('frame', here()); watch = performance.now() < watchUntil || rotating ? requestAnimationFrame(f) : 0; };
      if (!watch) watch = requestAnimationFrame(f);
    };
    /** 转屏中与收尾后 HOLD_MS 内逐帧守住锚点：系统（iOS）随后再改滚动位置，下一帧就改回来，
        不会像以前那样错位 0.2 秒再整页跳一下（2026-12-02 用户录屏）。手指一碰或滚轮就停 */
    const tick = () => {
      if (!rotating && performance.now() > holdUntil) { loop = 0; rotLog('hold end', here()); return; }
      const before = window.scrollY;
      put();
      if (window.scrollY !== before) rotLog(`fix ${Math.round(before)}→`, here());
      loop = requestAnimationFrame(tick);
    };
    const hold = () => { if (!loop) loop = requestAnimationFrame(tick); };
    const release = () => { holdUntil = 0; };

    const record = () => {
      frame = 0;
      if (rotating || sizeKey() !== size) return;
      // 刚转完的 1 秒内：自己补位置引起的滚动不记；用户自己滚了就提前结束这段，以免晚到的变化把人拽回去
      if (performance.now() <= graceUntil) { if (Math.abs(window.scrollY - ownY) <= 2) return; graceUntil = 0; }
      anchor = pickAnchor();
    };
    const onScroll = () => {
      rotLog('scroll', here());
      if (loop && Math.abs(window.scrollY - ownY) > 1) { put(); return; }   // 守位置期间被系统改动：当场改回
      if (!frame) frame = requestAnimationFrame(record);
    };
    const finish = () => {
      window.clearTimeout(settle); window.clearTimeout(cap);
      if (!rotating) return;
      // 立即结束「转屏中」：收尾两帧之间再来的 resize 不会触发第二次收尾和第二段淡入
      rotating = false; size = sizeKey(); wide = landscape();
      graceUntil = performance.now() + GRACE_MS;
      put();
      fading = root.classList.contains('rotate-dim') ? fadeIn() : [];
      // 有淡入（带 scale）时逐帧量位置不准，只在没有淡入时（iOS）继续守
      holdUntil = fading.length ? 0 : performance.now() + HOLD_MS;
      rotLog('finish', here()); watchFrames();
      // 隔两帧再放开过渡：锚点滚动触发的 scroll 先被各处按「转屏中」忽略（底栏收起见 useNavTuck）
      requestAnimationFrame(() => requestAnimationFrame(() => {
        if (rotating) return;   // 两帧内又开始了新一次转屏：类名留给它
        root.classList.remove('is-rotating', 'rotate-dim');
      }));
    };
    const begin = () => {
      if (!rotating) {
        rotating = true;
        root.classList.add('is-rotating');
        if (!IOS) root.classList.add('rotate-dim');
        cap = window.setTimeout(finish, MAX_MS);
        rotLog('begin', here()); watchFrames();
        hold();
      }
      window.clearTimeout(settle);
      settle = window.setTimeout(finish, SETTLE_MS);
    };
    /** 尺寸或安全区变化：转屏 → 开始/顺延；刚转完的晚到变化 → 只补位置；其余 → 只更新基准 */
    const onChange = (e?: Event) => {
      rotLog(e?.type ?? 'safe-area', here());
      // orientationchange 在 iOS 上先于尺寸变化派发：那时就开始守位置，不等 resize
      if (rotating || (coarse.matches && (landscape() !== wide || e?.type === 'orientationchange'))) {
        // 每次尺寸变化当场就把锚点滚回去（resize 在绘制前派发）：等排版稳定再补，iOS 截图转完后
        // 会先露出错位的一帧、再整页跳一下，看起来就是「闪」（2026-12-02 用户录屏）。稳定后再补一次兜底
        begin(); put(); return;
      }
      if (performance.now() <= graceUntil) {
        // 淡入带 scale，进行中量到的位置不准：等淡入结束再补
        size = sizeKey();
        void Promise.allSettled(fading.map(a => a.finished)).then(() => requestAnimationFrame(() => { if (performance.now() <= graceUntil) put(); }));
        return;
      }
      size = sizeKey();   // 键盘、工具栏伸缩等普通尺寸变化
    };

    const probe = document.createElement('div');
    probe.className = 'safe-probe';
    probe.setAttribute('aria-hidden', 'true');
    document.body.appendChild(probe);
    let first = true;   // ResizeObserver 挂上就回调一次，那次不是变化
    const ro = typeof ResizeObserver === 'undefined' ? null
      : new ResizeObserver(() => { if (first) { first = false; return; } onChange(); });
    const touch = {passive: true} as const;
    ro?.observe(probe);

    anchor = pickAnchor();
    window.addEventListener('scroll', onScroll, {passive: true});
    window.addEventListener('resize', onChange);
    window.addEventListener('orientationchange', onChange);
    window.addEventListener('touchstart', release, touch);
    window.addEventListener('wheel', release, touch);
    return () => {
      cancelAnimationFrame(frame); cancelAnimationFrame(loop); cancelAnimationFrame(watch);
      window.removeEventListener('touchstart', release);
      window.removeEventListener('wheel', release); window.clearTimeout(settle); window.clearTimeout(cap);
      root.classList.remove('is-rotating', 'rotate-dim');
      ro?.disconnect(); probe.remove();
      window.removeEventListener('scroll', onScroll);
      window.removeEventListener('resize', onChange);
      window.removeEventListener('orientationchange', onChange);
    };
  }, [rotLog, rotLogOn]);
  return toggleRotLog;
}
