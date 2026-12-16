// 金额换行时从当前可见高度过渡，视口变化直接跟随布局。
import {useLayoutEffect, useRef} from 'react';
import {durationToken, easingToken} from '../core/flip';

export function useAmountTransition<T extends HTMLElement>(key: string) {
  const ref = useRef<T>(null);
  const previous = useRef<{height: number; width: number; animation?: Animation} | null>(null);
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return;
    const old = previous.current;
    const from = old?.animation?.playState === 'running' ? el.offsetHeight : old?.height;
    old?.animation?.cancel();
    const height = el.offsetHeight, width = el.offsetWidth;
    previous.current = {height, width};
    if (!from || !height || old?.width !== width || !el.animate || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const frames = from === height ? [{opacity: .65}, {opacity: 1}]
      : [{height: from + 'px', overflow: 'clip'}, {height: height + 'px', overflow: 'clip'}];
    previous.current.animation = el.animate(frames, {duration: durationToken('--dur', 200), easing: easingToken('--ease-out')});
  }, [key]);
  return ref;
}
