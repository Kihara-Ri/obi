// 交给「查询」页的待办：
// - 条码 / 关键词：照片灯箱识别出条码、或库存搜索框「在资料库查」后写入，查询页取走直接搜索；
// - 核对某张副本（recordId）：详情页「发行资料 · 未核对」写入，查询页取走后带着这张去查，选中结果即绑定。
// 查询页挂载时（或已在查询页时收到事件）取走。
let pending = '';
let confirmId = '';
export const LOOKUP_QUEUED = 'lookup-queued';

export function queueLookup(code: string) {
  pending = code;
  window.dispatchEvent(new Event(LOOKUP_QUEUED));
}

export function queueConfirm(recordId: string) {
  confirmId = recordId;
  window.dispatchEvent(new Event(LOOKUP_QUEUED));
}

export function takeLookup(): string {
  const code = pending;
  pending = '';
  return code;
}

export function takeConfirm(): string {
  const id = confirmId;
  confirmId = '';
  return id;
}
