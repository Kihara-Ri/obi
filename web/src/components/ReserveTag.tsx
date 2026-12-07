// 库存里委托专辑的标签：「已预定 · 客户」＋「定金已结 / 定金未结」。卡片、列表行用 badge，专辑详情用 pill。
// 已结＝记下了这张的定金（记下即视为已收，交付时从尾款里扣，成交价仍全价算进收益）；未结＝还没记定金。
import type {Hold} from '../core/reservations';

export function ReserveTag({hold, kind = 'badge'}: {hold: Hold; kind?: 'badge' | 'pill'}) {
  return <>
    <span className={`${kind} reserved`}>已预定 · {hold.name}</span>
    <span className={`${kind} deposit ${hold.paid ? 'is-paid' : 'is-unpaid'}`}>{hold.paid ? '定金已结' : '定金未结'}</span>
  </>;
}
