// 专辑、副本、发行资料及实体插件的 API 数据模型。
import type {DiscCalibration} from '@diedu/album-engine/disc-calibration';
import type {Currency, RateQuote, Status} from '../types';
import type {VinylSpec} from './vinyl';
import type {AlbumDocument, PackagingSpec as EntityPackagingSpec, PackagingPhotoRole,
  PackagingPhotoRegion, PackagingWarpRow, AlbumCalibration} from '@diedu/album-engine/schema';
export type {PackagingStructure, PackagingPhotoRole, PackagingPhotoRegion, PackagingWarpRow} from '@diedu/album-engine/schema';
export type TwinCalibration = AlbumCalibration;
export interface TwinAccessory {id: string; kind: 'obi' | 'booklet' | 'inner-sleeve'; asset: string; origin: string; sourceUrl: string; sourceReleaseId?: string}
export interface TwinEntity {
  document?: AlbumDocument;
  packaging: PackagingSpec;
  components?: TwinAccessory[];
  surfaces: Partial<Record<PackagingPhotoRole, {asset: string; region?: PackagingPhotoRegion | null; warpRows?: PackagingWarpRow[]; discCalibration?: DiscCalibration; sourceUrl: string; origin: string}>>;
  release?: {id: string; title: string; url: string};
  calibration?: TwinCalibration;
  skill: string;
  warnings: string[];
}
export interface TwinJob {
  id: string; recordId: string;
  status: 'queued' | 'running' | 'needs_input' | 'succeeded' | 'failed' | 'interrupted' | 'cancelled' | 'stale';
  phase: string; message: string; error: string; seq: number;
  createdAt: string; updatedAt: string;
  instructions?: string; releaseId?: string;
  barcode?: string; barcodeSource?: 'manual' | 'photo' | 'record' | '';
  generationMode?: 'ai' | 'guided';
  candidates?: TwinReleaseCandidate[]; entity?: TwinEntity | null;
  models?: {version: string; modelSet: string; files: Record<string, {sha256: string; url: string}>};
}
export interface TwinIndex {
  epoch: string; revision: number; jobs: Record<string, TwinJob>;
  configured: boolean; skill: string;
}
/** Exact-barcode release review; separate from name-based recognition suggestions. */
export interface TwinReleaseCandidate {
  id: string; title: string; artist: string; date: string; country: string;
  barcode: string; catalogNumber: string; label: string; discCount: number;
  edition?: string; packaging?: string | null;
  editionReferences?: {origin: 'discogs'; status: 'verified' | 'missing' | 'unavailable' | 'mismatched' | 'ambiguous';
    id?: string; url?: string; title?: string; barcode?: string; catalogNumbers?: string[]; notes?: string;
    images?: {sourceId: string; url: string; type: string; width?: number; height?: number}[]}[];
  compatibleArtwork?: {releaseId: string; images: {sourceId: string; types: string[]}[]}[];
  media: {position: number; format: string; tracks: {position: number; title: string; length?: number}[]}[];
  url: string;
  artwork: {id: string; types: string[]; comment: string; previewUrl?: string;
    previewStatus?: 'available' | 'unavailable' | 'not_loaded'}[];
  artworkStatus: 'available' | 'missing' | 'unavailable';
}
export interface PackagingSpec extends EntityPackagingSpec {
  photos?: Partial<Record<PackagingPhotoRole, number>>;
  photoRegions?: Partial<Record<PackagingPhotoRole, PackagingPhotoRegion>>;
}

export interface CoverSource {
  title: string;
  artist: string;
  year?: string;
  provider?: string;
  page?: string;
  url?: string;
  country?: string;
}

/** Persistent musical Album, independent of any owned physical CD copies. */
export interface AlbumEntity {
  id: string;
  title: string;
  artist: string;
  musicBrainzReleaseGroupId: string | null;
  liked: boolean;
  createdAt: string;
}
export interface AlbumCatalog {
  albums: Record<string, AlbumEntity>;
  recordAlbumIds: Record<string, string>;
  favorites: Record<string, boolean>;
  collectedAt: Record<string, string>;
}

export interface AlbumRecord {
  rateQuote?: RateQuote;
  /** Viewer-only task assets, never submitted as ledger data. */
  modelSources?: Partial<Record<PackagingPhotoRole, {sourceUrl: string; origin: string}>>;
  modelTextures?: Partial<Record<PackagingPhotoRole, string>>;
  modelWarpRows?: Partial<Record<PackagingPhotoRole, PackagingWarpRow[]>>;
  modelDiscCalibrations?: Partial<Record<PackagingPhotoRole, DiscCalibration>>;
  modelAccessories?: (TwinAccessory & {source: string})[];
  modelCalibration?: TwinCalibration;
  id: string;
  /** 用户确认同款且同次采购时的库存组；仍按实体副本流转。 */
  stockLot?: string;
  title: string;
  artist: string;
  status: Status;
  date: string;
  currency: Currency;
  price: string;            // '' 表示待补
  rate?: string;            // 100日元兑人民币（state() 时由后端补）
  buyPostage?: string;      // 买入运费，与 price 同币种（2026-12-05 起；旧记录没有，按 0）
  coupon?: string;          // 优惠 / Coupon，与 price 同币种
  fees: string;
  actual: string;
  cost: string | null;      // null = 成本待补
  buyCost?: string;         // 仅运费待折算时下发：不含运费的买入成本，只用于单张显示
  cover: string;            // 封面引用（/api/cover/<内容哈希>.<ext>）或 ''
  coverSource?: CoverSource;
  location: string;
  version: string;
  legacyPackaging?: string; // 历史包装归档
  packaging?: PackagingSpec;
  pressing: string;
  obi: string;
  note: string;
  noteAlbum: string;
  photoCount: number;
  photoRevision?: number;
  revision: number;
  createdAt: string;
  shipmentId?: string;
  label?: string;           // 运输批次编号（如 261209-07），打包运输时生成、贴在包装上，发货时按它找；只读
  saleId?: string;
  previousStatus?: Status;
  listed?: boolean;         // 持有副本的上架标记，与位置和交易状态分开
  /** 单据上看不出的流转步骤，由操作记录推出（见 core/copy-history.ts）；of 是它原来所在的单据 */
  moves?: {kind: string; at: string; undone?: boolean; of?: string}[];
  listingOrder?: number;    // /api/state 中按有据可查的上架时间从早到晚编号
  askPrice?: string;        // 对外售价：导出清单时手动定的价，覆盖自动算的价（2026-12-08）；没有 = 自动算
  xianyuItemId?: string;     // 从保存的闲鱼商品链接提取
  /** Agent 保存的公开上架文案；needsReview = 保存后资料或照片变过 */
  salesCopy?: {title: string; body: string; needsReview?: boolean} | null;
  listingChannel?: string;
  listingUrl?: string;
  sourceId?: string;
  releaseYear?: string;
  rawRemark?: string;
  storage?: string;         // 实物存放位置，与购买渠道 location 分开
  releaseInfo?: ReleaseInfo;
  vinyl?: VinylSpec;        // 黑胶规格与品相（D-055），只有黑胶副本写
}

export interface ReleaseTrack {
  position: number;
  title: string;
  lengthMs?: number;
  /** 黑胶按面的编号（A1、B2）；CD 不写 */
  number?: string;
}

export interface ReleaseMedium {
  position: number;
  format: string;
  title: string;
  tracks: ReleaseTrack[];
}

export interface ReleaseInfo {
  catalogNumber?: string; barcode?: string; musicBrainzReleaseId?: string; discogsReleaseId?: string;
  deezerId?: string; itunesId?: string; ndlBibId?: string; barcodeConfirmedByUser?: string;
  manualRelease?: string; unofficial?: string; label?: string; country?: string; countryOverride?: string;
  /** A numeric or text catalog reference can describe a work without verifying a physical edition. */
  catalogKind?: 'digital' | ''; pendingRelease?: string;
  /** Registered by the selected source, for verification only. The copy keeps barcode. */
  barcodes?: string[];
  releaseDate?: string; edition?: string; packaging?: string; format?: string; discCount?: string;
  matrix?: string; extras?: string; observations?: string; tracklist?: string[]; media?: ReleaseMedium[];
  /** 同版多地区（实物无法区分）：候选发行国家代码与其余候选 id，均以「 / 」分隔；country 此时为空 */
  regionCandidates?: string; alternateReleaseIds?: string;
}

export interface ReleaseCandidate {
  id: string; title: string; artist: string; releaseInfo: ReleaseInfo;
  identifierMatch: boolean; url: string;
  source?: 'musicbrainz' | 'discogs' | 'deezer' | 'itunes' | 'ndl';
  /** Deezer / iTunes 候选自带封面（MusicBrainz 走 Cover Art Archive）；实体版也可能借来同码数字发行的封面 */
  cover?: string; coverSmall?: string;
  /** 并发检索合并时，同一版本（同条码 / 编号）在其他来源的条目 */
  alsoIn?: {id: string; source: string; url: string}[];
}
