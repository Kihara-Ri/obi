// 预定条目行尾的状态，只用图标（2026-12-08 用户：已找到、找到了都改成图标表达）。
// 同一个圆圈的两种状态，像待办勾选：待找是空心圆圈按钮（点了打开添加专辑，保存后记为找到），
// 找到 / 入手是实心绿圆打勾；在途换纸飞机（与底栏在途同一个图），已交付是淡色方盒。
// 文字留在 aria-label / title 里，读屏和长按仍能读到。
// 点圆圈记的找到（还没入库关联）可以再点一次退回待找（onUndo，2026-12-08 用户：点了找到无法在原处取消）；
// 已关联库里副本的不在这里退，免得误点解除关联，在条目详情里点「不是这张」。
import type {ReserveItem} from '../core/reservations';
import {BoxIco, CheckIco} from '../components/icons';
import {NavIcon} from '../components/navIcons';

export function FoundButton({label, onClick}: {label: string; onClick: () => void}) {
  return <button type="button" className="reserve-found" aria-label={label} title={label} onClick={onClick}>{CheckIco}</button>;
}

export function StateMark({status, transit, found, onUndo}: {status: ReserveItem['status']; transit?: boolean; found: string; onUndo?: () => void}) {
  const text = status === 'delivered' ? '已交付' : transit ? `${found} · 在途` : found;
  const className = `reserve-state is-${status}${transit ? ' is-transit' : ''}`;
  if (onUndo) return <button key="undo" type="button" className={className} aria-label={`${text}，点一下退回待找`} title={text}
    onClick={onUndo}>{CheckIco}</button>;
  return <span key={`${status}${transit ? ':t' : ''}`} className={className} role="img" aria-label={text} title={text}>
    {status === 'delivered' ? BoxIco : transit ? <NavIcon name="transit"/> : CheckIco}
  </span>;
}
