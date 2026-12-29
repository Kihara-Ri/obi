// 批量条按钮增减、改字时的过渡：留下的按钮从原来的位置和宽度滑到新的，新出现的淡入。
// 直接改宽度，不用 scale，文字不会被压扁。只看按钮的 data-act，同一个动作换了张数仍算同一个按钮。
import {useLayoutEffect, useRef} from 'react';
import type {RefObject} from 'react';
import {durationToken, easingToken} from '../core/flip';

export function useActionFlip(root: RefObject<HTMLElement | null>, layout: RefObject<string>) {
  const last = useRef<{key: string; boxes: Map<string, DOMRect>} | null>(null);
  useLayoutEffect(() => {
    const host = root.current;
    const layoutKey = layout.current;
    const prev = last.current;
    if (!host) { last.current = null; return; }
    if (prev?.key === layoutKey) return;
    const buttons = [...host.querySelectorAll<HTMLElement>('[data-act]')].filter(el => el.offsetWidth > 0);
    // 连点时从画面上的位置接着走：先量当前（动画中的）位置，再停掉旧动画量最终位置
    const shown = new Map(buttons.map(el => [el.dataset.act!, el.getBoundingClientRect()]));
    const running = new Set(buttons.filter(el => el.getAnimations().length).map(el => el.dataset.act!));
    for (const el of buttons) el.getAnimations().forEach(a => a.cancel());
    const boxes = new Map(buttons.map(el => [el.dataset.act!, el.getBoundingClientRect()]));
    last.current = {key: layoutKey, boxes};
    if (!prev || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const timing = {duration: durationToken('--dur-slow', 300), easing: easingToken('--ease-out', 'ease-out')};
    for (const el of buttons) {
      const act = el.dataset.act!;
      const from = running.has(act) ? shown.get(act) : prev.boxes.get(act);
      const to = boxes.get(act)!;
      if (!from) { el.animate([{opacity: 0}, {opacity: getComputedStyle(el).opacity}], timing); continue; }
      if (Math.abs(from.left - to.left) < 1 && Math.abs(from.width - to.width) < 1) continue;
      el.animate([
        {width: `${from.width}px`, transform: `translateX(${from.left - to.left}px)`},
        {width: `${to.width}px`, transform: 'none'},
      ], timing);
    }
  });
}
