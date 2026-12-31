// API 数据模型：与 storage.py 的 state() 输出一一对应。
// 金额一律是字符串（服务端 Decimal 量化到分），显示时再转 Number。
import {formatPackagingName, packagingDisplay} from './core/album-packaging';
import {copyEditionLabel, obiShown} from './core/copy-edition';
import {recordMedium} from './core/medium';
import {vinylTag} from './core/vinyl';
import {displayCopyRegion} from './core/release-metadata';
import type {AlbumRecord} from './core/album-types';
import type {BackupStatus} from './core/backup-types';
export type * from './core/album-types';
export type * from './core/backup-types';

export type Status = 'overseas' | 'transit' | 'domestic' | 'shipping' | 'sold' | 'trash';
export type SaleStatus = 'shipping' | 'complete' | 'cancelled' | 'returned' | 'refunded';
export type ShipmentStatus = 'transit' | 'arrived' | 'cancelled';
export type Currency = 'JPY' | 'CNY';
export type SortMode = 'new' | 'added' | 'cost' | 'artist' | 'listed';

export interface RateQuote {
  requestedDate: string;
  quoteDate: string | null;
  rate: string | null;
  source: string;
  status: 'exact' | 'previous' | 'pending' | 'future' | 'invalid' | 'unavailable';
  checkedAt: number | null;
  provisional: boolean;
}

export interface SaleItem {
  recordId: string;
  gross: string;
  fees: string;
  postage: string;
  /** 打包费分摊（2026-12-03 起；旧销售单没有） */
  packing?: string;
  refund: string;
  net: string;
  profit: string | null;
  /** 收货后才退款的：退款前的到手与利润，到账当月按它计 */
  netBefore?: string;
  profitBefore?: string | null;
  grossOriginal?: string;   // 日元售出：原币金额（人民币折算后留存，同运费口径）
  feesOriginal?: string;
  postageOriginal?: string;
  packingOriginal?: string;
  /** 退货时自己承担的寄回运费（人民币，按件均分） */
  returnPostage?: string;
}

export interface Sale {
  rateQuote?: RateQuote;
  id: string;
  date: string;
  status: SaleStatus;
  receivedDate: string;
  refundDate?: string;
  /** 还没发货就退款：专辑回到售出前的库存，平台扣费与运费已清零 */
  unshipped?: boolean;
  /** 已退货：自己承担的寄回运费（人民币），与寄出运费分开记，计入损失 */
  returnPostage?: string;
  gross: string;
  fees: string;
  postage: string;
  /** 打包费（整单共享、按张数平摊；旧销售单没有） */
  packing?: string;
  currency?: Currency;
  grossOriginal?: string;
  feesOriginal?: string;
  postageOriginal?: string;
  packingOriginal?: string;
  /** 闲鱼同步登记的订单事实：成交价以订单为准，不能在修改费用里改 */
  xianyuOrder?: unknown;
  address: string;
  note: string;
  channel: string;
  orderId: string;
  createdAt: string;
  items: SaleItem[];
  /** 委托交付：给谁交付、抵扣了多少定金（成交价仍是全价，定金是先收的那部分） */
  reservation?: {personId: string; name: string; deposit: string};
  /** 收款与发货进度（2026-12-24，见 core/sale-progress.ts）；都没有就是旧口径：款项已清、已经发出 */
  deposit?: string;
  /** 约定付尾款的日期 */
  due?: string;
  /** 收到尾款的日期 */
  balancePaid?: string;
  awaitingShip?: boolean;
  shippedDate?: string;
  /** 归属客户：同一位客户的待发货交易可以合并发出 */
  buyer?: {personId: string; name: string};
  shipGroup?: string;
}

export interface ShipmentItem {
  recordId: string;
  fee: string | null;
  feeOriginal?: string;
  /** 旧包裹没有关税和打包费分摊。 */
  duty?: string | null;
  dutyOriginal?: string;
  packing?: string | null;
  packingOriginal?: string;
}

export interface Shipment {
  rateQuote?: RateQuote;
  id: string;
  method: string;
  packingCurrency?: Currency;
  dutyCurrency?: Currency;
  ratePending?: boolean;
  cost: string | null;
  currency?: Currency;
  costOriginal?: string;
  /** 关税和打包费按张数平摊进成本。 */
  duty?: string | null;
  dutyOriginal?: string;
  packing?: string | null;
  packingOriginal?: string;
  date: string;
  note: string;
  status: ShipmentStatus;
  arrivedDate: string;
  createdAt: string;
  items: ShipmentItem[];
  /** 运输批次号（发货日期 YYMMDD，同日第二批起加 B、C…）；编号上线（2026-12-10）前的包裹没有 */
  batch?: string;
}

export interface AuditEntry {
  id: number;
  at: string;
  action: string;
  /** 操作数据（JSON 文本）；MCP 写入时含 via（调用方） */
  data?: string;
}

export interface AppState {
  format: 'album-ledger';
  schema: number;
  records: AlbumRecord[];
  sales: Sale[];
  shipments: Shipment[];
  audit: AuditEntry[];
  settings: Record<string, unknown>;
  modules?: {enabled: ModuleFlags; configured: boolean; needsSetup: boolean; startPage?: StartPage}; // 旧运行进程尚未重启时可能缺失
  rateService?: { days: number; latest: string | null; neededDates?: string[]; retryAt?: number | null; error?: string };
  service?: { login: boolean; version?: string; backup: BackupStatus };
}

export interface ModuleFlags {
  acquisition: boolean;
  trading: boolean;
  circulation: boolean;
  showcase: boolean;
}

export type StartPage = 'domestic' | 'gallery';

export const SALE_NAMES: Record<SaleStatus, string> = {
  shipping: '售出中', complete: '已售出', cancelled: '已撤销',
  returned: '已退货', refunded: '已退款',
};

// 实物版次和侧标独立于 MusicBrainz 发行资料；未填写不代表无侧标。
export function labelTags(r: Pick<AlbumRecord, 'releaseInfo' | 'pressing' | 'obi' | 'version' | 'packaging' | 'vinyl'>): string[] {
  const region = displayCopyRegion(r.releaseInfo, r.pressing);
  const p = copyEditionLabel(region, obiShown(region, r.obi));
  return [p, mediumTag(r), packagingText(formatPackagingName(r.version, r.packaging))].filter(Boolean);
}

/** 黑胶副本的介质标签（12″ 黑胶）；CD 是常态不标（D-055） */
function mediumTag(r: Pick<AlbumRecord, 'releaseInfo' | 'vinyl'>): string {
  return recordMedium(r.releaseInfo) === 'vinyl' ? vinylTag(r.vinyl, r.releaseInfo) : '';
}

/** 摘要里的包装用中文名（「待核对」写成「包装待核对」）。 */
function packagingText(pkg: string): string {
  return !pkg ? '' : pkg === '待核对' ? '包装待核对' : packagingDisplay(pkg).name;
}

/** 列表行的地区、文字元信息与包装图标分开。待核对的包装提供文字状态。 */
export function metaTokens(r: AlbumRecord): {region: string; details: string[]; packaging: {kind: string; name: string} | null} {
  const pkg = formatPackagingName(r.version, r.packaging);
  const region = displayCopyRegion(r.releaseInfo, r.pressing);
  return {
    region,
    details: [mediumTag(r), obiShown(region, r.obi), pkg === '待核对' ? '包装待核对' : ''].filter((x): x is string => !!x),
    packaging: pkg && pkg !== '待核对' ? packagingDisplay(pkg) : null,
  };
}
