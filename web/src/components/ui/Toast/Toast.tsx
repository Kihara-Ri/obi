// Toast：全局消息提示。顶部中间弹出的毛玻璃胶囊，左侧实心圆点 + 符号标明级别（ok ✓ / warn ! / err ×）。
// 生命周期由本组件的定时器统一驱动（不依赖动画结束事件，减少动态效果下也一样可靠）：
//   · 停留时长按级别区分——错误要让人读完，所以比成功久；
//   · 鼠标悬停或键盘聚焦时暂停计时，移开后接着走；
//   · 点一下立即关闭；
//   · 错误用 role=alert（读屏立即朗读），其余 role=status。
// 动效（2026-11-21）：从屏幕顶端弹性落下、图标圆点弹出、✓ 一笔画出；消失时收回顶端；
// 上一条还在显示就来了新的，不再先硬切掉再重新落下，而是原地轻轻换一下内容（swap）。
// 灵动岛（2026-12-26 用户：通知简陋、灵动岛没用上）：手机主屏幕 App 在灵动岛机型上，通知变成从岛里长出来的黑色胶囊，
//   状态栏下方页头中央的小胶囊，保留两侧按钮与正文。动作、对象、撤销在一行高度内排列。
//   消失时收回成岛的大小再淡掉。其他设备仍是顶部毛玻璃胶囊。拆分与判断见 core/notice.ts，iOS 原生同口径（IslandNotice）。
// 撤销按钮底部有一道随剩余时间退去的细线，暂停计时它也停住。细线用 requestAnimationFrame 按计时器剩余毫秒直接写缩放，
//   不用 8 秒的 CSS 动画：长动画会让「等界面稳定」的验收一直等不到空闲。
import {useEffect, useRef, useState} from 'react';
import type {ReactNode} from 'react';
import type {ToastAction, ToastKind} from '../../../state/AppContext';
import {hasIsland, splitNotice} from '../../../core/notice';
import './Toast.css';

/** 各级别停留时长，毫秒 */
const SHOW_MS: Record<ToastKind, number> = {ok: 2000, warn: 3500, err: 6000};
/** 带操作按钮的 toast 停留时长，给用户足够时间反应 */
const ACTION_MS = 8000;
/** 淡出时长，与 Toast.css 的 toast-out 保持一致 */
const LEAVE_MS = 260;
/** 收回灵动岛比普通淡出多一段：先缩回岛的大小，再淡掉 */
const ISLAND_LEAVE_MS = 380;
/** 当前是否有一条正显示（未在淡出）的 toast：新来的据此决定是落下还是原地换内容 */
let showing = false;

const glyph = (children: ReactNode) => <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="3"
  strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false">{children}</svg>;
const ICONS: Record<ToastKind, ReactNode> = {
  ok: glyph(<polyline points="5 12.5 10 17.5 19 7"/>),
  warn: glyph(<><line x1="12" y1="6" x2="12" y2="13.5"/><line x1="12" y1="18" x2="12" y2="18"/></>),
  err: glyph(<><line x1="7" y1="7" x2="17" y2="17"/><line x1="17" y1="7" x2="7" y2="17"/></>),
};

export interface ToastProps {
  kind: ToastKind;
  text: string;
  /** 可选操作按钮（如「撤销」）；点击后执行并立即关闭，停留时间延长到 8 秒 */
  action?: ToastAction;
  onDone: () => void;
}

export function Toast({kind, text, action, onDone}: ToastProps) {
  const [leaving, setLeaving] = useState(false);
  const [swap] = useState(() => showing);
  const [island] = useState(hasIsland);
  const [paused, setPaused] = useState(false);
  const showMs = action ? ACTION_MS : SHOW_MS[kind];

  // 计时器：left = 当前阶段剩余毫秒，step = 到点要做的事；暂停时记下剩余，恢复后接着走
  const timer = useRef(0);
  const left = useRef(showMs);
  const startedAt = useRef(0);
  const step = useRef<() => void>(() => {});
  const phase = useRef<'show' | 'leave'>('show');
  const doneRef = useRef(onDone);
  doneRef.current = onDone;

  const arm = (ms: number) => {
    window.clearTimeout(timer.current);
    left.current = ms;
    startedAt.current = performance.now();
    timer.current = window.setTimeout(() => step.current(), ms);
  };
  const leave = () => {
    phase.current = 'leave';
    showing = false;
    setLeaving(true);
    step.current = () => doneRef.current();
    arm(island ? ISLAND_LEAVE_MS : LEAVE_MS);
  };

  useEffect(() => {
    step.current = leave;
    showing = true;
    arm(showMs);
    return () => { window.clearTimeout(timer.current); showing = false; };
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // 剩余时间细线：只在带操作按钮时跑，按计时器的剩余毫秒写缩放
  const drain = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    if (!action) return;
    let frame = 0;
    const paint = () => {
      const el = drain.current;
      if (el) {
        const rest = phase.current !== 'show' ? 0
          : !el.closest('[data-paused]') ? left.current - (performance.now() - startedAt.current) : left.current;
        el.style.transform = `scaleX(${Math.max(0, Math.min(1, rest / showMs))})`;
      }
      if (phase.current === 'show') frame = requestAnimationFrame(paint);
    };
    frame = requestAnimationFrame(paint);
    return () => cancelAnimationFrame(frame);
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  const pause = () => {
    if (phase.current !== 'show') return;
    window.clearTimeout(timer.current);
    left.current = Math.max(0, left.current - (performance.now() - startedAt.current));
    setPaused(true);
  };
  const resume = () => {
    if (phase.current !== 'show') return;
    setPaused(false);
    arm(left.current);
  };

  const {lead, detail} = island ? splitNotice(text) : {lead: '', detail: text};
  return (
    <div id="toast" className={kind + (island ? ' island' : '') + (leaving ? ' leaving' : swap ? ' swap' : '')}
         role={kind === 'err' ? 'alert' : 'status'} aria-live={kind === 'err' ? 'assertive' : 'polite'}
         data-paused={paused || undefined} data-ms={showMs} title={text} aria-label={text}
         onPointerEnter={pause} onPointerLeave={resume} onFocus={pause} onBlur={resume}
         onClick={() => { if (phase.current === 'show') { window.clearTimeout(timer.current); leave(); } }}>
      <span className="toast-flank">
        <span className="toast-ico" aria-hidden="true">{ICONS[kind]}</span>
      </span>
      <span className="toast-copy">
        {lead ? <span className="toast-lead">{lead}</span> : null}
        {detail ? <span className="toast-text">{detail}</span> : null}
      </span>
      {action ? <span className="toast-flank is-end">
        <button type="button" className="toast-action"
                onClick={e => { e.stopPropagation(); window.clearTimeout(timer.current); leave(); action.run(); }}>
          <span className="toast-track" aria-hidden="true"><span className="toast-drain" ref={drain}/></span><span className="toast-action-label">{action.label}</span>
        </button>
      </span> : null}
    </div>
  );
}
