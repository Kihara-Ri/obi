// 保存载荷：以打开时的快照合并表单值；隐藏的购买信息沿用原值，改动金额/币种/日期后清空实际成本。
import {remapPackagingPhotos} from '../../core/album-packaging';
import {prefs} from '../../core/prefs';
import {recordMedium} from '../../core/medium';
import {cleanVinyl} from '../../core/vinyl';
import {RECORD_METADATA_FIELDS} from '../../core/record-metadata';
import type {AlbumRecord, Status} from '../../types';
import type {RecordValues} from './context';
import type {PhotoSlot} from '../../core/photos';

export function buildPayload(base: Partial<AlbumRecord>, v: RecordValues, where: Status | null,
                             slots: PhotoSlot[], acquisition: boolean) {
  const payload: Record<string, unknown> = {...base, ...v, status: v.status || where || base.status};
  delete payload.cost;
  delete payload.rate;
  const openedPrice = base.currency === 'JPY' && base.price !== ''
    ? String(Math.round(Number(base.price))) : (base.price || '');
  if (acquisition && (v.price !== openedPrice || v.currency !== base.currency || v.date !== base.date
      || moneyChanged(base, v))) payload.actual = '';
  if (!acquisition) {
    // 隐藏的购买信息沿用原值；编辑收藏资料不能补日期或清空原金额。
    for (const key of ['price', 'date', 'currency', 'location', 'fees', 'actual', 'buyPostage', 'coupon'] as const)
      payload[key] = base[key] ?? (key === 'currency' ? 'CNY' : key === 'fees' || key === 'buyPostage' || key === 'coupon' ? '0' : '');
  }
  const ok = slots.map((_, i) => i).filter(i => !('error' in slots[i]));
  payload.photos = ok.map(i => {
    const p = slots[i];
    return 'existing' in p ? p.existing : 'data' in p ? (p.upload ? {upload: p.upload} : p.data) : '';
  });
  payload.packaging = remapPackagingPhotos(v.packaging, ok);
  // 黑胶规格只属于黑胶副本：换成 CD / 其他时清掉（D-055）
  payload.vinyl = recordMedium(v.releaseInfo) === 'vinyl' ? cleanVinyl(v.vinyl) : null;
  if (acquisition) {
    prefs.set('location', v.location);
    prefs.set('currency', v.currency);
  }
  return payload;
}

/** 买入运费 / 优惠与打开时不同（日元按取整后比较）：原先登记的实际人民币支出不再对应 */
export function moneyChanged(base: Partial<AlbumRecord>, v: Pick<RecordValues, 'buyPostage' | 'coupon'>) {
  return (['buyPostage', 'coupon'] as const).some(k => Number(v[k] || 0) !== Number(base[k] || 0)
    && !(base.currency === 'JPY' && Math.round(Number(base[k] || 0)) === Number(v[k] || 0)));
}

/** 编辑只提交资料与照片；购买信息不回传，由服务器保留。 */
export function buildMetadataPayload(base: Partial<AlbumRecord>, v: RecordValues, slots: PhotoSlot[]) {
  const payload = buildPayload(base, v, null, slots, false);
  return Object.fromEntries(['id', 'revision', 'photos', ...RECORD_METADATA_FIELDS]
    .filter(key => key in payload).map(key => [key, payload[key]]));
}
