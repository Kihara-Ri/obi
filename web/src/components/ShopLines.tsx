// 购买渠道的两排横滑：项按估算宽度平衡地分到上下两排，两排一起横向滑动，高度固定为两排（项少时只排一排）。
// bottom 为真的项固定在下排（连锁品牌：点开后标签要向下延伸接上分店面板）。分排规则见 core/shop-groups 的 splitLines。
import type {ReactNode, Ref} from 'react';
import {splitLines} from '../core/shop-groups';

export function ShopLines<T>({items, width, bottom, render, className, label, labelledBy, ref}: {
  items: T[];
  width: (t: T) => number;
  bottom?: (t: T) => boolean;
  render: (t: T) => ReactNode;
  className: string;
  label?: string;
  labelledBy?: string;
  ref?: Ref<HTMLDivElement>;
}) {
  const lines = splitLines(items, width, bottom);
  return (
    <div className={`shop-scroll ${className}`} ref={ref} role="group" aria-label={label} aria-labelledby={labelledBy}>
      {lines.map((line, i) => line.length ? <div className="shop-line" key={i}>{line.map(render)}</div> : null)}
    </div>
  );
}
