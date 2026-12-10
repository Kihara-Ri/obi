// 待确认买入（MCP draft_purchase 写入，settings['purchase-drafts-v1']）：读取与带入「添加专辑」表单的字段。
import type {AlbumRecord, Currency} from '../types';

export const DRAFTS_KEY = 'purchase-drafts-v1';

export interface PurchaseDraft {
  id: string; artist: string; title: string; currency: Currency; price: string; buyPostage?: string; date?: string;
  location?: string; url?: string; catalogNumber?: string; barcode?: string; condition?: string; note?: string;
  createdAt: string; via?: string;
  /** 为委托里哪条找的，及当时是谁要的（「自己」或客户称呼）；入账时那条自动记为已找到 */
  wantedItemId?: string; wantedFor?: string;
}

export function draftsOf(settings: Record<string, unknown>): PurchaseDraft[] {
  const box = settings[DRAFTS_KEY] as {drafts?: PurchaseDraft[]} | undefined;
  return Array.isArray(box?.drafts) ? box.drafts : [];
}

/** 「JPY 1,800 · 店铺」 */
export function draftPrice(d: PurchaseDraft): string {
  const n = Number(d.price);
  return d.currency === 'JPY' ? `JP¥${n.toLocaleString('zh-CN', {maximumFractionDigits: 0})}`
    : `¥${n.toLocaleString('zh-CN', {minimumFractionDigits: 2, maximumFractionDigits: 2})}`;
}

/** 草稿 → 新增表单的初始字段；条码 / 唱片编号由表单自己去查发行版。备注带上品相、理由和商品链接。 */
export function draftFields(d: PurchaseDraft, fallbackDate: string): Partial<AlbumRecord> & {purchaseDraft: string} {
  const note = [d.condition ? `品相：${d.condition}` : '', d.note ?? '', d.url ?? ''].filter(Boolean).join('\n');
  return {title: d.title, artist: d.artist, currency: d.currency, price: d.price, buyPostage: d.buyPostage ?? '0',
    date: d.date ?? fallbackDate, ...(d.location ? {location: d.location} : {}), note, purchaseDraft: d.id};
}
