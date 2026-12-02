// 作品行右侧的收藏状态标记：已收藏（实底 + 对勾 + 张数）、曾收藏（描边 + 回环箭头）、待确认（虚线框 + 问号）。
// 形状、图标、文字三重区分，不只靠颜色；未收藏不挂标记（整行变淡）。
// 状态或张数变化时（如 待确认 → ✓ 1 张）新标记淡入放大到位；首次渲染不播。
import {useState} from 'react';
import type {WorkStatus} from '../../core/work-ownership';

const svg = (d: string) => (
  <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.6"
       strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d={d}/></svg>
);
export const CheckIcon = svg('M5 12.5l4.5 4.5L19 7.5');
export const AskIcon = svg('M9.2 9a3 3 0 1 1 4.3 2.7c-.9.5-1.5 1.2-1.5 2.3M12 18h.01');
const WasIcon = svg('M4 12a8 8 0 1 0 2.4-5.7M4 4v4.5h4.5');

export function WorkBadge({status, count}: {status: WorkStatus; count: number}) {
  const sig = `${status}:${count}`;
  const [seen, setSeen] = useState({sig, changed: false});
  if (seen.sig !== sig) setSeen({sig, changed: true});
  const cls = seen.changed ? ' is-changed' : '';
  if (status === 'owned') {
    return <span key={sig} className={`work-state owned${cls}`} aria-label={`已收藏 ${count} 张`}>{CheckIcon}{count} 张</span>;
  }
  if (status === 'was') return <span key={sig} className={`work-state was${cls}`}>{WasIcon}曾收藏</span>;
  if (status === 'pending') return <span key={sig} className={`work-state pending${cls}`}>{AskIcon}待确认</span>;
  return null;
}
