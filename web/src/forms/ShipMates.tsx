// 合并发货的勾选列表：同一位客户其余还没发出的交易。发货表单与委托交付共用。
import type {Sale} from '../types';
import {useApp} from '../state/AppContext';
import {yuan} from '../core/format';
import {owedOf} from '../core/sale-progress';

export function ShipMates({sales, chosen, onToggle}: {sales: Sale[]; chosen: string[]; onToggle: (id: string) => void}) {
  const app = useApp();
  return <div className="ship-mates" role="group" aria-label="一起发出">
    <p className="small-note">一起发出，运费按张数分到每一笔</p>
    {sales.map(s => {
      const titles = s.items.map(i => app.rec(i.recordId)?.title).filter(Boolean).join('、') || '这笔交易';
      return <label key={s.id} className="check-line">
        <input type="checkbox" checked={chosen.includes(s.id)} onChange={() => onToggle(s.id)}/>
        <span>{titles}{owedOf(s) ? <small> 还差尾款 {yuan(owedOf(s))}</small> : null}</span>
      </label>;
    })}
  </div>;
}

/** 默认勾上款项已清的；还差尾款的由用户自己决定要不要先发 */
export const defaultMates = (sales: Sale[]) => sales.filter(s => !owedOf(s)).map(s => s.id);
