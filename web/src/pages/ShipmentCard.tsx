// 海外在途：包裹卡片（在途 / 已签收可回滚）。
import {daysSince, shipFeeText} from '../core/format';
import type {Shipment, ShipmentItem} from '../types';
import {useApp} from '../state/AppContext';
import {AlbumSummary} from '../components/AlbumSummary';
import {openDetail} from '../forms/DetailDrawer';
import {openConfirm} from './SaleCard';
import {openShipmentEdit} from '../forms/ShipmentEditForm';
import {ShipmentStack} from '../components/ShipmentStack/ShipmentStack';
import {openLabelSheet} from '../forms/LabelSheetForm';

export function ShipmentCard({s, arrived, onArtist, onDetail, expanded}: {
  s: Shipment; arrived: boolean; onArtist: (artist: string) => void;
  /** 批次抽屉里：点专辑回到带「返回」的详情；列表展开 */
  onDetail?: (id: string) => void; expanded?: boolean;
}) {
  const app = useApp();
  const days = daysSince(s.date);
  const feeOf = new Map(s.items.map(i => [i.recordId, i]));
  const recs = s.items.map(i => app.rec(i.recordId)).filter((r): r is NonNullable<typeof r> => !!r);
  // 每张的运输分摊 = 运费份额 + 打包费份额（2026-12-03；旧包裹没有打包费）
  const packed = Number(s.packing || 0) !== 0;
  const add = (a?: string, b?: string) => (Number(a || 0) + Number(b || 0)).toFixed(2);
  const share = (i?: ShipmentItem) => !i ? '' : shipFeeText(s.currency,
    i.feeOriginal === undefined ? undefined : add(i.feeOriginal, i.packingOriginal), add(i.fee, i.packing));
  return (
    <article className={`shipment-card${arrived ? ' arrived' : ''}`} data-id={s.id}>
      <div className="shipment-head">
        <span className="method">{s.method}</span>
        {s.batch ? <span className="pill batch" title="运输批次">批次 {s.batch}</span> : null}
        {arrived
          ? <span className="pill domestic">已签收 {s.arrivedDate}</span>
          : <span className="pill transit">在途 {days} 天</span>}
        <span className="meta">
          {s.date} 发货 · {s.items.length} 张 · 运费 {shipFeeText(s.currency, s.costOriginal, s.cost)}
          {Number(s.packing || 0) ? ` · 打包 ${shipFeeText(s.currency, s.packingOriginal, s.packing || '0')}` : null}
          {s.note ? <><br/>{s.note}</> : null}   {/* 备注单独一行，不在运费后面折成半句 */}
        </span>
        <span className="spacer"/>
        <div className="actions">
          {arrived ? (
            <button onClick={() => openConfirm(app, 'undo_arrive', {id: s.id})}>回滚签收</button>
          ) : (
            <>
              <button className="primary" onClick={() => openConfirm(app, 'arrive', {id: s.id, arriveCount: s.items.length})}>确认签收</button>
              <button onClick={() => openShipmentEdit(app, s.id)}>编辑</button>
              {s.batch ? <button onClick={() => openLabelSheet(app, s.id)} aria-label="打印标签">标签</button> : null}
              <button className="quiet" onClick={() => openConfirm(app, 'cancel_shipment', {id: s.id})}>撤销运输</button>
            </>
          )}
        </div>
      </div>
      <ShipmentStack records={recs} defaultOpen={expanded}>
        <div className="shipment-items">
          {recs.map(r => (
            <AlbumSummary key={r.id} r={r} onDetail={() => onDetail ? onDetail(r.id) : openDetail(app, r.id)} onArtist={onArtist} packagingIconOnly={!arrived}
              money={<><small>{packed ? '运费+打包分摊' : '运费分摊'}</small><b>{share(feeOf.get(r.id))}</b></>}/>
          ))}
        </div>
      </ShipmentStack>
    </article>
  );
}
