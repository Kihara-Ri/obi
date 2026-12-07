// 预定条目行尾的状态，只用图标（2026-12-08 用户：已找到、找到了都改成图标表达）。
// 同一个圆圈的两种状态，像待办勾选：待找是空心圆圈按钮（点了打开添加专辑，保存后记为找到），
// 找到 / 入手是实心绿圆打勾；在途换纸飞机（与底栏在途同一个图），已交付是淡色方盒。
// 文字留在 aria-label / title 里，读屏和长按仍能读到。
import type {ReserveItem} from '../core/reservations';
import {BoxIco, CheckIco} from '../components/icons';
import {NavIcon} from '../components/navIcons';

export function FoundButton({label, onClick}: {label: string; onClick: () => void}) {
  return <button type="button" className="reserve-found" aria-label={label} title={label} onClick={onClick}>{CheckIco}</button>;
}

export function StateMark({status, transit, found}: {status: ReserveItem['status']; transit?: boolean; found: string}) {
  const text = status === 'delivered' ? '已交付' : transit ? `${found} · 在途` : found;
  return <span key={`${status}${transit ? ':t' : ''}`} className={`reserve-state is-${status}${transit ? ' is-transit' : ''}`}
    role="img" aria-label={text} title={text}>
    {status === 'delivered' ? BoxIco : transit ? <NavIcon name="transit"/> : CheckIco}
  </span>;
}
