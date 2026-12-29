// 运输批次：专辑详情里的「运回 / 在途」入口行，以及点开后的批次抽屉（复用海外在途的包裹卡片）。
// 入口只放一个日期（已签收 = 签收日；在途 = 发货日），发货日与签收日都在抽屉里的卡片上。
// 抽屉里能直接签收 / 回滚，所以旧批次不必回「海外在途」页找（那里只列最近 6 批签收）。
import {useRef} from 'react';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import type {AlbumRecord, Shipment} from '../types';
import {NavRow} from '../components/ui/NavRow';
import {Collapse} from '../components/ui/Collapse';
import {BoxIco} from '../components/icons';
import {openDetail} from '../forms/DetailDrawer';
import {openArtistDrawer} from '../forms/ArtistDrawer';
import {ShipmentCard} from './ShipmentCard';
import {dayText} from '../core/format';

export function openShipmentDrawer(app: AppCtx, id: string) {
  app.openDrawer({title: '运输批次', content: <ShipmentBody id={id}/>,
    back: {label: '返回专辑详情', run: () => { app.backDrawer(); }}});
}

function ShipmentBody({id}: {id: string}) {
  const app = useApp();
  const s = app.state.shipments.find(x => x.id === id);
  if (!s) return <p className="small-note">这批运输已不存在。</p>;
  const back = {label: '返回运输批次', run: () => { app.backDrawer(); }};
  return <div className="shipment-sheet">
    <ShipmentCard s={s} arrived={s.status === 'arrived'} expanded
      onDetail={rid => openDetail(app, rid, back)}
      onArtist={name => openArtistDrawer(app, name, {back})}/>
  </div>;
}

/** 这张专辑所在的（未撤销的）运输批次；没走过运输就是 undefined */
function shipmentOf(app: AppCtx, r: AlbumRecord): Shipment | undefined {
  if (!app.modules.circulation || !r.shipmentId) return undefined;
  const s = app.state.shipments.find(x => x.id === r.shipmentId);
  return s && s.status !== 'cancelled' ? s : undefined;
}

export function ShipmentEntry({r}: {r: AlbumRecord}) {
  const app = useApp();
  const s = shipmentOf(app, r);
  // 收起时保留上一次的内容，让行随高度平滑收走，而不是先变空再收（红线 6）
  const last = useRef(s);
  if (s) last.current = s;
  const shown = last.current;
  const arrived = shown?.status === 'arrived';
  return <Collapse open={!!s}>
    {shown ? <NavRow icon={BoxIco} title={<span key={arrived ? 'a' : 't'} className="ship-entry-value">{arrived ? '运回' : '在途'}</span>}
      value={<span key={`${shown.status}${shown.arrivedDate}${shown.date}`} className="ship-entry-value">
        {arrived ? dayText(shown.arrivedDate) : `${dayText(shown.date)}发货`}</span>}
      ariaLabel={arrived ? `运回 ${dayText(shown.arrivedDate)}，查看运输批次` : `在途，${dayText(shown.date)}发货，查看运输批次`}
      onClick={() => openShipmentDrawer(app, shown.id)}/> : null}
  </Collapse>;
}
