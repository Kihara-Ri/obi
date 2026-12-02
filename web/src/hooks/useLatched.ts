// 记住最近一次「有内容」的值：容器收起时内容先别消失，等 Collapse 收完高度再说。
// 例：最后一张待确认副本被确认后，待确认框要带着原内容平滑收起，而不是先变空再塌下去。
// 用 ref 而不是 state：传入的常是每次渲染新建的数组，存进 state 会无限重渲染。
import {useRef} from 'react';

export function useLatched<T>(value: T, present: boolean): T {
  const kept = useRef(value);
  if (present) kept.current = value;
  return present ? value : kept.current;
}
