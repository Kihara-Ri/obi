// NeedChips：表单底栏「还差 N 项」——列出保存前还缺的项，点一项跳到对应字段。
// 补上一项：那一枚缩小淡出，其余平移补位（FLIP），数字跟着换；全部补齐整行收起（Collapse）。
// 时长、缓动只读 token；减少动态效果时只保留淡入淡出（playFlip 自身不播）。
import {useEffect, useLayoutEffect, useRef, useState} from 'react';
import {Collapse} from '../ui/Collapse';
import {captureRects, durationToken, playFlip, type Rects} from '../../core/flip';
import './NeedChips.css';

export interface NeedItem {key: string; label: string}
export interface NeedChipsProps {
  items: NeedItem[];
  onPick: (key: string) => void;
  /** 给整行的 id（保存按钮用 aria-describedby 指向它） */
  id?: string;
  /** 读屏与标题用的说明，默认「还差 N 项」 */
  title?: (count: number) => string;
}
interface Shown extends NeedItem {leaving: boolean}

/** 新列表与正在显示的合并：消失的留在原位标记退场，新增的插在它在新列表里的前一项之后。 */
function merge(shown: Shown[], items: NeedItem[]): Shown[] {
  const now = new Map(items.map(i => [i.key, i]));
  const out: Shown[] = shown.map(s => now.has(s.key) ? {...now.get(s.key)!, leaving: false} : {...s, leaving: true});
  items.forEach((item, i) => {
    if (out.some(s => s.key === item.key)) return;
    const after = i ? out.findIndex(s => s.key === items[i - 1].key) : -1;
    out.splice(after + 1, 0, {...item, leaving: false});
  });
  return out;
}

export function NeedChips({items, onPick, id, title = n => `还差 ${n} 项`}: NeedChipsProps) {
  const sig = items.map(i => i.key).join('|');
  const [state, setState] = useState(() => ({sig, shown: items.map(i => ({...i, leaving: false}))}));
  const changed = state.sig !== sig;
  if (changed) setState(s => ({sig, shown: merge(s.shown, items)}));   // 渲染期派生，退场那一帧不先消失
  const list = useRef<HTMLUListElement>(null);
  const last = useRef<Rects>(new Map());
  const pending = useRef<Rects | null>(null);
  useLayoutEffect(() => {
    const flip = pending.current ?? (changed ? last.current : null);
    pending.current = null;
    if (flip) playFlip(flip);
    last.current = captureRects(list.current?.children ?? []);
  });
  useEffect(() => {
    if (!state.shown.some(s => s.leaving)) return;
    const timer = window.setTimeout(() => {
      pending.current = captureRects(list.current?.children ?? []);
      setState(s => ({...s, shown: s.shown.filter(x => !x.leaving)}));
    }, durationToken('--dur', 180));
    return () => window.clearTimeout(timer);
  }, [state.shown]);
  const count = items.length;
  // 收起时带着最后一次的数字收，不先变成 0
  const shownCount = useRef(count);
  if (count) shownCount.current = count;
  return <Collapse open={count > 0} className="need-chips">
    <div id={id} className="need-chips-row" role="group" aria-label={title(shownCount.current)}>
      <span className="need-chips-title" aria-hidden="true">还差 <b key={shownCount.current}>{shownCount.current}</b> 项</span>
      <ul ref={list}>
        {state.shown.map(s => <li key={s.key} className={s.leaving ? 'is-leaving' : undefined}>
          <button type="button" className="need-chip" tabIndex={s.leaving ? -1 : undefined}
            onClick={() => onPick(s.key)}>{s.label}</button>
        </li>)}
      </ul>
    </div>
  </Collapse>;
}
