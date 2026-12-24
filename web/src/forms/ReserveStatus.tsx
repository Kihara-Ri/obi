// 预定条目行尾的状态：能点的是圆圈，只读的是灰底小标签（2026-12-24 用户：勾和在途标志长得一样，看不出哪个能点）。
// 待找 ↔ 点圆圈记的找到（还没入库关联）是同一个勾选圈 FoundToggle：点一下实心绿圈打勾，再点退回空心（2026-12-08 用户：
// 点了找到无法在原处取消；打勾和取消的效果做得更好）。同一个按钮只换状态，不换元素：点下立即变（不等服务端），
// 失败退回原样；变的那一下圈弹一下、勾一笔画出、外面散开一圈淡绿光环，取消时圈收一下、勾淡回去。
// 已关联库里副本的、在途、已交付是不能点的 StateMark：退回会解除关联，太容易误点，
// 在条目详情里点「不是这张」。文字都在 aria-label / title 里，读屏和长按仍能读到。
import {useEffect, useRef, useState} from 'react';
import type {ReserveItem} from '../core/reservations';
import {BoxIco} from '../components/icons';
import {NavIcon} from '../components/navIcons';
import './ReserveStatus.css';

const TICK = <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M5.5 12.5l4.2 4.2L18.5 7.8" pathLength={1}/></svg>;

/** 待找 / 找到的勾选圈；onToggle 收到要变成的状态，做完（成功或失败）才返回 */
export function FoundToggle({on, found, onToggle}: {on: boolean; found: string; onToggle: (next: boolean) => Promise<unknown>}) {
  const [shown, setShown] = useState<boolean | null>(null);
  const [touched, setTouched] = useState(false);
  const value = shown ?? on;
  // 提示条上「撤销」改的状态也要有动效；刚渲染出来时不放（整页的勾不该一起弹）
  const mounted = useRef(false);
  useEffect(() => { if (mounted.current) setTouched(true); mounted.current = true; }, [on]);
  const click = async () => {
    if (shown !== null) return;
    setTouched(true); setShown(!value);
    try { await onToggle(!value); } finally { setShown(null); }
  };
  const label = value ? `${found}，点一下退回待找` : '找到了';
  return <button type="button" className={`reserve-found${value ? ' is-on' : ''}${touched ? ' is-touched' : ''}`}
    aria-label={label} aria-pressed={value} title={value ? found : '找到了'} onClick={() => void click()}>{TICK}</button>;
}

export function StateMark({status, transit, found}: {status: ReserveItem['status']; transit?: boolean; found: string}) {
  const text = status === 'delivered' ? '已交付' : transit ? `${found} · 在途` : found;
  return <span key={`${status}${transit ? ':t' : ''}`} className={`reserve-state is-${status}${transit ? ' is-transit' : ''}`}
    role="img" aria-label={text} title={text}>
    {status === 'delivered' ? BoxIco : transit ? <NavIcon name="transit"/> : null}
    {status === 'delivered' ? '已交付' : transit ? '在途' : found}
  </span>;
}
