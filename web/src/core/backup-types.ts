// 备份状态与备份文件的 API 数据模型，由 types.ts 转出。
import type {AlbumRecord, Sale, Shipment} from '../types';


export interface BackupStatus {
  last: string | null;
  count: number;
  error: string;
}

export interface BackupFile {
  format: 'album-ledger';
  createdAt: string;
  records: AlbumRecord[];
  sales: Sale[];
  shipments?: Shipment[];
}
