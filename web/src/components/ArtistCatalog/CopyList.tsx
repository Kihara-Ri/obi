// 副本列表：增删都平滑。新出现的行高度从 0 展开并淡入；被移走的行先收起淡出，动画结束再卸载。
// 首次渲染不播动画；系统「减少动态效果」时直接增删（CSS 动画被全局关闭，也就等不到 animationend）。
import {useState} from 'react';
import type {ReactNode} from 'react';
import {useReducedMotion} from '../../hooks/useReducedMotion';
import './CopyList.css';

interface Entry<T> {key: string; item: T; entering: boolean; leaving: boolean}

export interface CopyListProps<T> {
  items: T[];
  keyOf(item: T): string;
  render(item: T): ReactNode;
  label?: string;
  className?: string;
}

/** 新顺序为主；离开的行插回它原来前一行的后面，原地收起。 */
function merge<T>(prev: Entry<T>[], items: T[], keyOf: (t: T) => string, reduced: boolean): Entry<T>[] {
  const next: Entry<T>[] = items.map(item => {
    const key = keyOf(item);
    const old = prev.find(e => e.key === key);
    return {key, item, entering: !reduced && (!old || (old.entering && !old.leaving)), leaving: false};
  });
  if (reduced) return next;
  prev.forEach((e, i) => {
    if (next.some(n => n.key === e.key)) return;
    const before = prev.slice(0, i).reverse().find(p => next.some(n => n.key === p.key));
    const at = before ? next.findIndex(n => n.key === before.key) + 1 : 0;
    next.splice(at, 0, {...e, entering: false, leaving: true});
  });
  return next;
}

export function CopyList<T>({items, keyOf, render, label, className = ''}: CopyListProps<T>) {
  const reduced = useReducedMotion();
  const [state, setState] = useState(() => ({
    items, entries: items.map(item => ({key: keyOf(item), item, entering: false, leaving: false})),
  }));
  let entries = state.entries;
  if (state.items !== items) {
    entries = merge(state.entries, items, keyOf, reduced);
    setState({items, entries});
  }
  const settle = (key: string) => setState(s => ({
    ...s,
    entries: s.entries.filter(e => !(e.key === key && e.leaving))
      .map(e => (e.key === key ? {...e, entering: false} : e)),
  }));
  return (
    <ul className={`copy-list is-animated${className ? ` ${className}` : ''}`} aria-label={label}>
      {entries.map(e => (
        <li key={e.key} className={`copy-item${e.entering ? ' is-entering' : ''}${e.leaving ? ' is-leaving' : ''}`}
            inert={e.leaving} aria-hidden={e.leaving || undefined}
            onAnimationEnd={ev => { if (ev.target === ev.currentTarget) settle(e.key); }}>
          <div className="copy-item-inner">{render(e.item)}</div>
        </li>
      ))}
    </ul>
  );
}
