// 委托交付时，已定好定金的专辑直接按定金成交，只显示金额，点一下才换成输入框。
// amount：这张已定的价格；due：还要收的尾款（没有 = 定金即全款）；没定的不传，照常显示输入框（children）。普通售出不要用。
import type {ReactNode} from 'react';
import {useRef, useState} from 'react';
import {flushSync} from 'react-dom';
import {Collapse} from '../components/ui/Collapse';
import {yuan} from '../core/format';
import './PaidPrice.css';

export function PaidPrice({amount, due, title, children}: {amount?: string; due?: string; title: string; children: ReactNode}) {
  const hint = due ? `尾款 ${yuan(Number(due))}` : '定金已结';
  const [editing, setEditing] = useState(false);
  const box = useRef<HTMLDivElement>(null);
  if (amount === undefined) return <>{children}</>;
  const edit = () => {
    // 输入框要先解除 inert 才能聚焦；留在同一次点按里，手机才会弹出键盘
    flushSync(() => setEditing(true));
    box.current?.querySelector('input')?.focus({preventScroll: true});
  };
  return <div className="paid-price" ref={box}>
    <Collapse open={!editing}>
      <button type="button" className="paid-price-show" aria-label={`${title}：${yuan(Number(amount))}，${hint}，点按修改`} onClick={edit}>
        <b>{yuan(Number(amount))}</b><small>{hint}</small>
      </button>
    </Collapse>
    <Collapse open={editing}>{children}</Collapse>
  </div>;
}
