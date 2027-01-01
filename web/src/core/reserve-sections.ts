// 委托清单按状态分段与「已找到」那行的一句话，对照 iOS ObiReserve/ReserveSections.swift。段内保持原顺序。
import type {ReserveItem} from './reservations';

export function reserveSections(items: ReserveItem[], statusOf: (recordId: string) => string | undefined) {
  const of = (status: ReserveItem['status']) => items.filter(i => i.status === status);
  const found = of('found');
  // 能交付：已找到且副本在库，在途的要等到货
  const ready = found.filter(i => i.recordId && ['overseas', 'domestic'].includes(statusOf(i.recordId) ?? '')).length;
  const unlinked = found.filter(i => !i.recordId).length;
  const foundNote = [ready ? `其中 ${ready} 张可交付` : '', unlinked ? `${unlinked} 张待入库` : ''].filter(Boolean).join('　');
  return {wanted: of('wanted'), found, delivered: of('delivered'), foundNote};
}
