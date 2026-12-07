// 手机抽屉里就地输入（2026-12-07 用户定案，取代 2026-10-28 的聚焦输入层）：点哪个框就在哪个框里打字，不弹浮层。
// 键盘是盖在抽屉上的另一层：抽屉不缩、不平移，正文底部补 --kb 的滚动余量，所以页面元素不被挤压。
// 难点是 WebKit：聚焦一个会被键盘盖住的框时，它会自己平移可视视口去露出这个框，和抽屉的滚动锁互相拉扯（2026-10-28 录屏的「上移又弹回」）。
// 做法：点按时如果这个框在键盘会盖住的位置，先在手势内聚焦一个贴在屏幕顶部的透明代理框（键盘照常弹出，WebKit 认为没有东西被盖住，不平移），
// 同时把抽屉正文平滑滚到让这个框露在键盘上方，滚完再把焦点无滚动地交给真正的框。本来就露在外面的框直接聚焦，什么都不动。
// 键盘真实高度到了（visualViewport resize）再按实际高度补一次平滑对齐；键盘收起时先平滑滚回余量以内，再撤掉余量，不会一下跳回。
// 不接管：只读 / 禁用、非文字类型（勾选、日期等）。
import {useEffect} from 'react';
import type {RefObject} from 'react';

type Field = HTMLInputElement | HTMLTextAreaElement;
const NON_TEXT = new Set(['checkbox', 'radio', 'file', 'date', 'time', 'datetime-local', 'month', 'week',
  'range', 'color', 'hidden', 'button', 'submit', 'reset', 'image']);
const TAP_SLOP = 10;
const KB_GUESS = 0.42;      // 键盘真实高度到来前按屏高的这一比例估算
const MARGIN = 14;          // 框离键盘上沿 / 正文顶的最小留白
const DURATION = 320;

function typable(t: EventTarget | null, root: HTMLElement): t is Field {
  if (!(t instanceof HTMLInputElement || t instanceof HTMLTextAreaElement) || !root.contains(t)) return false;
  if (t.readOnly || t.disabled || t.dataset.kbProxy !== undefined) return false;
  return t instanceof HTMLTextAreaElement || !NON_TEXT.has(t.type);
}

/** 代码里要聚焦抽屉中的某个框（如点「新店铺」后展开的输入框）时用它：手机抽屉里走同一条就地输入路径（不平移、平滑对齐），
 *  其它情况就是普通的无滚动聚焦。须在点按手势内调用，iOS 才会弹键盘。 */
export function focusInPlace(el: HTMLInputElement | HTMLTextAreaElement | null | undefined) {
  if (!el) return;
  if (el.dispatchEvent(new CustomEvent('kb-take', {bubbles: true, cancelable: true}))) el.focus({preventScroll: true});
}

const easeOut = (x: number) => 1 - Math.pow(1 - x, 3);
const reduced = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches;

export function useInPlaceFields(rootRef: RefObject<HTMLElement | null>, media: string) {
  useEffect(() => {
    const root = rootRef.current;
    if (!root) return;
    const mq = window.matchMedia(media);
    const vv = window.visualViewport;
    const proxy = document.createElement('input');
    proxy.dataset.kbProxy = '';
    proxy.className = 'kb-proxy';
    proxy.tabIndex = -1;
    proxy.setAttribute('aria-hidden', 'true');
    root.appendChild(proxy);

    let kb = 0;              // 当前补的余量（键盘高度，真实或估算）
    let anim = 0;
    let pending: Field | null = null;
    let lastBody: HTMLElement | null = null;
    const measured = () => vv ? Math.max(0, Math.round(window.innerHeight - vv.height - vv.offsetTop)) : 0;
    const setKb = (px: number) => { kb = px; root.style.setProperty('--kb', `${px}px`); };
    const bodyOf = (el: Element) => el.closest<HTMLElement>('.drawer-body');
    const typing = () => typable(document.activeElement, root) || document.activeElement === proxy;

    const stop = () => { cancelAnimationFrame(anim); anim = 0; };
    const scrollTo = (body: HTMLElement, to: number, done?: () => void) => {
      stop();
      const from = body.scrollTop;
      const end = Math.max(0, Math.min(to, body.scrollHeight - body.clientHeight));
      if (Math.abs(end - from) < 1 || reduced()) { body.scrollTop = end; done?.(); return; }
      const t0 = performance.now();
      const step = (now: number) => {
        const x = Math.min(1, (now - t0) / DURATION);
        body.scrollTop = from + (end - from) * easeOut(x);
        if (x < 1) anim = requestAnimationFrame(step); else { anim = 0; done?.(); }
      };
      anim = requestAnimationFrame(step);
    };
    // 这个框要滚多少才能露在键盘上方（0 = 已经露着）。框比可见区还高（长备注）时对齐顶部
    const offsetFor = (el: Field, keyboard: number) => {
      const body = bodyOf(el);
      if (!body) return 0;
      const r = el.getBoundingClientRect(), b = body.getBoundingClientRect();
      const top = b.top + MARGIN, bottom = Math.min(b.bottom, window.innerHeight - keyboard) - MARGIN;
      if (r.top >= top && r.bottom <= bottom) return 0;
      if (r.height > bottom - top || r.top < top) return r.top - top;
      return r.top - (top + (bottom - top - r.height) * 0.35);
    };
    const reveal = (el: Field, keyboard: number, done?: () => void) => {
      const body = bodyOf(el), d = offsetFor(el, keyboard);
      if (body) lastBody = body;
      if (!body || !d) { done?.(); return; }
      scrollTo(body, body.scrollTop + d, done);
    };
    const handOver = (el: Field) => {
      pending = null;
      if (!el.isConnected) { proxy.blur(); return; }
      el.focus({preventScroll: true});
      if (el.type !== 'number') { try { el.setSelectionRange(el.value.length, el.value.length); } catch { /* 部分类型不支持选区 */ } }
    };

    const take = (el: Field) => {
      const keyboard = typing() ? kb || measured() : Math.round(window.innerHeight * KB_GUESS);
      setKb(Math.max(kb, keyboard));
      if (!offsetFor(el, keyboard)) { stop(); handOver(el); return; }
      // 要滚：先让代理框接住键盘（同类键盘，免得中途换键盘类型），滚到位再交焦点
      proxy.inputMode = el.inputMode || (el.type === 'number' ? 'decimal' : 'text');
      proxy.enterKeyHint = el.enterKeyHint || 'done';
      pending = el;
      if (!typing()) proxy.focus({preventScroll: true});
      reveal(el, keyboard, () => handOver(el));
    };

    let start: {x: number; y: number; el: Field} | null = null;
    const onStart = (e: TouchEvent) => {
      const t = e.touches[0];
      stop();
      start = e.touches.length === 1 && mq.matches && typable(e.target, root) ? {x: t.clientX, y: t.clientY, el: e.target} : null;
    };
    const onMove = (e: TouchEvent) => {
      const t = e.touches[0];
      if (start && Math.hypot(t.clientX - start.x, t.clientY - start.y) > TAP_SLOP) start = null;
    };
    const onEnd = (e: TouchEvent) => {
      const s = start;
      start = null;
      if (!s || !e.cancelable || e.target !== s.el || document.activeElement === s.el) return;   // 已在编辑：放行，原生放光标
      e.preventDefault();
      take(s.el);
    };
    const onMouseDown = (e: MouseEvent) => {
      if (e.button !== 0 || !mq.matches || !typable(e.target, root) || document.activeElement === e.target) return;
      e.preventDefault();
      take(e.target);
    };
    const onTake = (e: Event) => {
      if (!mq.matches || !typable(e.target, root)) return;
      e.preventDefault();
      take(e.target);
    };
    // label、Tab、程序聚焦等其它途径：已经聚焦了，只补对齐
    const onFocusIn = (e: FocusEvent) => {
      if (!mq.matches || !typable(e.target, root) || e.target === pending) return;
      const el = e.target;
      const keyboard = kb || measured() || Math.round(window.innerHeight * KB_GUESS);
      setKb(Math.max(kb, keyboard));
      requestAnimationFrame(() => reveal(el, keyboard));
    };
    const onViewport = () => {
      if (!mq.matches) return;
      const h = measured();
      if (h > 80) {
        const grew = h > kb + 1;
        setKb(h);
        const el = pending ?? (typable(document.activeElement, root) ? document.activeElement : null);
        if (grew && el && !anim) reveal(el, h, pending ? () => handOver(el) : undefined);
      } else if (kb && !pending && !typing()) {
        // 键盘收起：先把正文平滑滚回余量以内，再撤余量，避免滚动位置被一下截断
        const body = lastBody?.isConnected ? lastBody : null;
        const max = body ? body.scrollHeight - kb - body.clientHeight : 0;
        if (body && body.scrollTop > max) scrollTo(body, max, () => setKb(0)); else setKb(0);
      }
    };

    root.addEventListener('touchstart', onStart, {passive: true, capture: true});
    root.addEventListener('touchmove', onMove, {passive: true, capture: true});
    root.addEventListener('touchend', onEnd, {passive: false, capture: true});
    root.addEventListener('mousedown', onMouseDown, true);
    root.addEventListener('focusin', onFocusIn, true);
    root.addEventListener('kb-take', onTake);
    vv?.addEventListener('resize', onViewport);
    return () => {
      stop();
      root.removeEventListener('touchstart', onStart, true);
      root.removeEventListener('touchmove', onMove, true);
      root.removeEventListener('touchend', onEnd, true);
      root.removeEventListener('mousedown', onMouseDown, true);
      root.removeEventListener('focusin', onFocusIn, true);
      root.removeEventListener('kb-take', onTake);
      vv?.removeEventListener('resize', onViewport);
      proxy.remove();
      root.style.removeProperty('--kb');
    };
  }, [rootRef, media]);
}
