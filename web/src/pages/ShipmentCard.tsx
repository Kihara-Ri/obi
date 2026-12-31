import {lotGroups,stockLotPhotoSource} from '../core/stock-lots';
import {CamIco} from '../components/icons';
// 海外在途：包裹卡片（在途 / 已签收可回滚）。
import {useEffect, useRef, useState} from 'react';
import {dayText, daysSince, shipMethod} from '../core/format';
import type {Shipment} from '../types';
import {useApp} from '../state/AppContext';
import {AlbumSummary} from '../components/AlbumSummary';
import {openDetail} from '../forms/DetailDrawer';
import {openConfirm} from './SaleCard';
import {openShipmentEdit} from '../forms/ShipmentEditForm';
import {ShipmentStack} from '../components/ShipmentStack/ShipmentStack';
import {openLabelSheet} from '../forms/LabelSheetForm';
import {ShipmentCosts} from '../components/ShipmentCosts/ShipmentCosts';
import {CalendarIco, QuoteIco, StackIco} from '../components/icons';
import {Collapse} from '../components/ui';

export function ShipmentCard({s, arrived, onArtist, onDetail, expanded, focusCopyId}: {
  s: Shipment; arrived: boolean; onArtist: (artist: string) => void;
  /** 批次抽屉里：点专辑回到带「返回」的详情；列表展开 */
  onDetail?: (id: string) => void; expanded?: boolean; focusCopyId?: string;
}) {
  const app = useApp();
  const days = daysSince(s.date);
  const recs = s.items.map(i => app.rec(i.recordId)).filter((r): r is NonNullable<typeof r> => !!r);
  const target = useRef<HTMLDivElement>(null);
  const didLocate = useRef(false);
  const [located, setLocated] = useState(false);
  const available = expanded && !!focusCopyId && recs.some(r => r.id === focusCopyId);
  useEffect(() => {
    const row = target.current;
    const body = row?.closest<HTMLElement>('.drawer-body');
    const layer = row?.closest<HTMLElement>('.drawer-page');
    if (!available || !row || !body || !layer || didLocate.current) return;
    let cancelled = false;
    let timer: number | undefined;
    // Wait for the actual page-push animation, not a guessed duration. Scroll only
    // the current drawer, never the underlying page, and do not override a manual gesture.
    const locate = () => {
      if (cancelled || didLocate.current || !row.isConnected || layer.matches('.is-covered,.is-leaving')) return;
      didLocate.current = true;
      const box = body.getBoundingClientRect(), rect = row.getBoundingClientRect();
      const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
      body.scrollTo({top: body.scrollTop + rect.top - box.top - (body.clientHeight - rect.height) / 2,
        behavior: reduced ? 'instant' : 'smooth'});
      setLocated(true);
    };
    const cancel = () => { cancelled = true; didLocate.current = true; };
    body.addEventListener('pointerdown', cancel, {passive: true});
    body.addEventListener('wheel', cancel, {passive: true});
    const frame = requestAnimationFrame(() => {
      if (cancelled) return;
      const animations = layer.getAnimations().filter(a => a.playState === 'running');
      void Promise.allSettled(animations.map(a => a.finished)).then(locate);
      timer = window.setTimeout(locate, 1200);
    });
    return () => {
      cancelled = true;
      cancelAnimationFrame(frame);
      if (timer !== undefined) window.clearTimeout(timer);
      body.removeEventListener('pointerdown', cancel);
      body.removeEventListener('wheel', cancel);
    };
  }, [available, focusCopyId]);
  return (
    <article className={`shipment-card${arrived ? ' arrived' : ''}`} data-id={s.id}>
      <div className="shipment-head">
        <span className="method">{shipMethod(s.method)}</span>
        {s.batch ? <span className="pill batch" title="运输批次">批次 {s.batch}</span> : null}
        {arrived
          ? <span className="pill domestic">已签收{s.arrivedDate ? ` ${dayText(s.arrivedDate)}` : ''}</span>
          : <span className="pill transit">在途 {days} 天</span>}
        {/* 发货日期与张数改成图标短句，备注单独一行；金额收进下面的金额区（2026-12-16） */}
        <div className="meta">
          <span className="ship-meta-line">
            {s.date ? <span className="ship-meta-item">{CalendarIco}{dayText(s.date)}发货</span> : null}
            <span className="ship-meta-item">{StackIco}{s.items.length} 张</span>
          </span>
          <Collapse open={Boolean(s.note)}>
            <span className="ship-meta-item ship-note">{QuoteIco}{s.note}</span>
          </Collapse>
        </div>
        <div className="ship-costs-wrap"><ShipmentCosts s={s}/></div>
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
          {lotGroups(recs,'shipment').map(g => {
            const r=g.records.find(r=>available&&r.id===focusCopyId)??g.representative;
            const focused=available&&g.records.some(r=>r.id===focusCopyId);
            const photo=stockLotPhotoSource(r,app.state.records);
            const detail=(id:string)=>onDetail?onDetail(id):openDetail(app,id);
            return <div key={g.id} ref={focused?target:undefined}
              className={focused?`shipment-focused-copy${located?' is-located':''}`:'shipment-copy'}
              data-shipment-focus={focused?'true':undefined}>
              {focused?<span className="shipment-focus-label">当前唱片</span>:null}
              <AlbumSummary r={r} onDetail={()=>detail(r.id)} onArtist={onArtist} packagingIconOnly={!arrived}
                coverOverlay={<>
                  {g.records.length>1?<span className="stock-quantity" aria-label={`库存 ×${g.records.length}`}>×{g.records.length}</span>:null}
                  {photo.photoCount?<span className="photo-flag">{CamIco}{photo.photoCount}</span>:null}
                </>}/>
              {g.records.length>1?<details className="shipment-lot-labels"><summary>查看 {g.records.length} 张编号</summary>
                {g.records.map(member=><button key={member.id} className="quiet" onClick={()=>detail(member.id)}>{member.label??member.title}</button>)}
              </details>:null}
            </div>;
          })}
        </div>
      </ShipmentStack>
    </article>
  );
}
