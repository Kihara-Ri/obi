// 手机跟手翻页与松手归位、按钮连按和边界回弹。开合动画由 Lightbox 控制。
import {useEffect, useRef, useState, type MouseEvent as ReactMouseEvent, type PointerEvent as ReactPointerEvent} from 'react';
import {advanceGalleryMotion, clampGalleryPosition, galleryReleaseVelocity, releaseGalleryMotion} from '../../core/gallery-motion';
import type {useLightboxZoom} from './lightboxZoom';
import type {GalleryMotionState} from '../../core/gallery-motion';

type View = {list: string[]; pos: number};
// rail = 展示板块的滑行/对齐状态；rubber = 两端外拖的回弹（rail 入口会钳制位置，回弹须在钳制外走）
type Motion = {kind: 'rail'; state: GalleryMotionState} | {kind: 'rubber'; target: number};
const RUBBER = 0.3;        // 两端再往外拖的阻尼比例
const LB_SETTLE = 36;      // 灯箱归位比展示板块（24/s）更紧：落回整数张更快更果断
const RUBBER_SETTLE = 26;  // 两端回弹同调收紧

export function useLightboxRail(pinchZoom: ReturnType<typeof useLightboxZoom>) {
  const [view, setView] = useState<View | null>(null);
  // 翻页进行中按钮跟目标位置走（同 useGalleryMotion 的 navigationTarget）：
  // round(pos) 会先一步抵达边界把按钮拆掉，快速连按就没法延展目标了。
  const [navTarget, setNavTarget] = useState<number | null>(null);
  const latest = useRef({view});
  latest.current = {view};
  const posRef = useRef(0);
  const motion = useRef<Motion | null>(null);
  const frame = useRef(0);
  const lastAt = useRef(0);
  const gesture = useRef<{id: number; x: number; y: number; start: number; moved: boolean;
    axis: '' | 'x' | 'y'; samples: Array<{position: number; at: number}>} | null>(null);
  const trailingClick = useRef(false);
  const reduced = useRef(window.matchMedia('(prefers-reduced-motion: reduce)').matches);

  const apply = (pos: number) => {
    posRef.current = pos;
    setView(prev => prev ? {...prev, pos} : prev);
  };
  const stopMotion = () => {
    if (frame.current) cancelAnimationFrame(frame.current);
    frame.current = 0;
    motion.current = null;
    lastAt.current = 0;
    setNavTarget(null);
  };
  const schedule = () => {
    if (!frame.current) frame.current = requestAnimationFrame(tick);
  };
  // 落到最近的整数张：多指接管、系统取消或减少动态效果时的收尾。
  const settleToRound = () => {
    const cur = latest.current.view;
    if (!cur) return;
    const n = cur.list.length;
    const pos = posRef.current;
    const target = clampGalleryPosition(Math.round(clampGalleryPosition(pos, 0, n - 1)), 0, n - 1);
    if (reduced.current || pos === target) {stopMotion(); apply(target); return;}
    stopMotion();
    motion.current = pos < 0 || pos > n - 1
      ? {kind: 'rubber', target}
      : {kind: 'rail', state: {position: pos, velocity: 0, phase: 'settle', target}};
    lastAt.current = performance.now();
    schedule();
  };
  const tick = (at: number) => {
    frame.current = 0;
    const cur = latest.current.view;
    const m = motion.current;
    if (!cur || !m) return;
    const seconds = lastAt.current ? Math.min(64, Math.max(0, at - lastAt.current)) / 1000 : 0;
    lastAt.current = at;
    if (m.kind === 'rubber') {
      const pos = m.target + (posRef.current - m.target) * Math.exp(-RUBBER_SETTLE * seconds);
      if (Math.abs(pos - m.target) < 0.0005) {apply(m.target); motion.current = null; setNavTarget(null); return;}
      apply(pos);
    } else {
      const next = advanceGalleryMotion(m.state, seconds, 0, cur.list.length - 1, true, LB_SETTLE);
      motion.current = {kind: 'rail', state: next};
      apply(next.position);
      if (next.phase === 'idle') {motion.current = null; lastAt.current = 0; setNavTarget(null); return;}
    }
    schedule();
  };
  const step = (by: number) => {
    const cur = latest.current.view;
    if (!cur || cur.list.length < 2) return;
    const n = cur.list.length;
    const pending = motion.current?.kind === 'rail' ? motion.current.state.target : null;
    const continuing = pending !== null && Math.sign(pending - posRef.current) === by;
    const velocity = continuing && motion.current?.kind === 'rail' ? motion.current.state.velocity : 0;
    const base = continuing ? pending : Math.round(posRef.current);
    const target = clampGalleryPosition(base + by, 0, n - 1);
    stopMotion();
    if (reduced.current || target === posRef.current) {apply(target); return;}
    motion.current = {kind: 'rail', state: {position: posRef.current, velocity, phase: 'settle', target}};
    setNavTarget(target);
    lastAt.current = performance.now();
    schedule();
  };
  useEffect(() => {
    const mq = window.matchMedia('(prefers-reduced-motion: reduce)');
    const onChange = () => {reduced.current = mq.matches;};
    mq.addEventListener('change', onChange);
    return () => {
      mq.removeEventListener('change', onChange);
      if (frame.current) cancelAnimationFrame(frame.current);
    };
  }, []);
  const onPointerDown = (e: ReactPointerEvent<HTMLDivElement>) => {
    const mode = pinchZoom.down(e);
    if (mode === 'pinch') {gesture.current = null; stopMotion(); settleToRound(); return;} // 第二指落下：翻页手势让位给捏合
    if (mode === 'pan') return; // 已放大：单指平移，不翻页
    const cur = latest.current.view;
    if (!cur || cur.list.length < 2 || e.pointerType === 'mouse') return;
    if (!e.isPrimary) {gesture.current = null; settleToRound(); return;} // 多指接管：结束拖动并落位
    stopMotion(); // 从手势 or 动画的当前位置直接接管
    trailingClick.current = false;
    gesture.current = {id: e.pointerId, x: e.clientX, y: e.clientY, start: posRef.current,
      moved: false, axis: '', samples: [{position: posRef.current, at: e.timeStamp}]};
  };
  const onPointerMove = (e: ReactPointerEvent<HTMLDivElement>) => {
    if (pinchZoom.move(e)) {if (e.cancelable) e.preventDefault(); return;}
    const g = gesture.current;
    if (!g || g.id !== e.pointerId || !latest.current.view) return;
    const dx = e.clientX - g.x;
    const dy = e.clientY - g.y;
    if (!g.moved && Math.hypot(dx, dy) < 3) return;
    if (!g.moved) {
      g.moved = true;
      g.axis = Math.abs(dx) >= Math.abs(dy) ? 'x' : 'y';
      try {e.currentTarget.setPointerCapture(e.pointerId);} catch { /* 合成指针可能已被取消 */ }
    }
    if (e.cancelable) e.preventDefault();
    if (g.axis !== 'x') return; // 竖向手势不动轨道
    const n = latest.current.view.list.length;
    const raw = g.start - dx / window.innerWidth;
    const pos = raw < 0 ? raw * RUBBER : raw > n - 1 ? (n - 1) + (raw - (n - 1)) * RUBBER : raw;
    g.samples.push({position: pos, at: e.timeStamp});
    g.samples = g.samples.filter(sample => e.timeStamp - sample.at <= 120);
    apply(pos);
  };
  const finishGesture = (e: ReactPointerEvent<HTMLDivElement>, cancelled: boolean, includeFinal: boolean) => {
    const g = gesture.current;
    if (!g || g.id !== e.pointerId) return;
    if (g.moved && includeFinal) onPointerMove(e); // 末点也计入释放速度
    gesture.current = null;
    if (!g.moved) return; // 普通点按，交给 click
    trailingClick.current = true;
    const cur = latest.current.view;
    if (!cur) return;
    const n = cur.list.length;
    const pos = posRef.current;
    if (cancelled || g.axis !== 'x' || reduced.current) {settleToRound(); return;}
    if (pos < 0 || pos > n - 1) {
      motion.current = {kind: 'rubber', target: pos < 0 ? 0 : n - 1};
    } else {
      const state = releaseGalleryMotion(pos, galleryReleaseVelocity(g.samples), 0, n - 1, true);
      if (state.phase === 'idle') return; // 已停在整数张上
      motion.current = {kind: 'rail', state};
    }
    lastAt.current = performance.now();
    schedule();
  };
  const onPointerUp = (e: ReactPointerEvent<HTMLDivElement>) => {
    if (pinchZoom.up(e)) {
      gesture.current = null;
      // 缩放 / 平移收尾后浏览器可能补发 click；短暂拦截，且不遗留给下一次真正的点按（捏合不一定有 click）
      trailingClick.current = true;
      window.setTimeout(() => {trailingClick.current = false;}, 80);
      return;
    }
    finishGesture(e, false, true);
  };
  const onPointerCancel = (e: ReactPointerEvent<HTMLDivElement>) => {
    if (pinchZoom.up(e)) {gesture.current = null; return;}
    finishGesture(e, true, false);
  };
  const onLostCapture = (e: ReactPointerEvent<HTMLDivElement>) => {
    if (e.target !== e.currentTarget || !gesture.current?.moved) return;
    gesture.current = null;
    trailingClick.current = true;
    settleToRound();
  };
  // 拖动收尾后浏览器补发的 click 会因指针捕获落在根元素上，这里拦掉。
  const onClickCapture = (e: ReactMouseEvent<HTMLDivElement>) => {
    if (e.detail === 0) {trailingClick.current = false; return;} // 键盘合成的 click
    if (!trailingClick.current) return;
    trailingClick.current = false;
    e.preventDefault();
    e.stopPropagation();
  };
  // 翻到另一张时回到 1×；触控板捏合（ctrl+滚轮）在灯箱打开期间接管页面缩放。
  const shownIndex = view ? clampGalleryPosition(Math.round(view.pos), 0, view.list.length - 1) : -1;
  useEffect(() => { pinchZoom.reset(); }, [shownIndex]);
  useEffect(() => {
    if (!view) return;
    const onWheel = (e: WheelEvent) => { if (e.target instanceof Element && e.target.closest('#lightbox')) pinchZoom.wheel(e); };
    document.addEventListener('wheel', onWheel, {passive: false});
    return () => document.removeEventListener('wheel', onWheel);
  }, [view !== null]);
  const events = {onPointerMove, onPointerUp, onPointerCancel, onLostPointerCapture: onLostCapture, onClickCapture};
  return {view, setView, latest, posRef, reduced, gesture, navTarget, step, stopMotion, onPointerDown, events};
}
