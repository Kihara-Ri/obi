// 运输批次抽屉（复用海外在途的包裹卡片），从流转记录等处点开。
// 抽屉里能直接签收 / 回滚，所以旧批次不必回「海外在途」页找（那里只列最近 6 批签收）。
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import {openDetail} from '../forms/DetailDrawer';
import {openArtistDrawer} from '../forms/ArtistDrawer';
import {ShipmentCard} from './ShipmentCard';

export function openShipmentDrawer(app: AppCtx, id: string, backLabel = '返回专辑详情', focusCopyId?: string) {
  app.openDrawer({title: '运输批次', content: <ShipmentBody id={id} focusCopyId={focusCopyId}/>,
    back: {label: backLabel, run: () => { app.backDrawer(); }}});
}

function ShipmentBody({id, focusCopyId}: {id: string; focusCopyId?: string}) {
  const app = useApp();
  const s = app.state.shipments.find(x => x.id === id);
  if (!s) return <p className="small-note">这批运输已不存在。</p>;
  const back = {label: '返回运输批次', run: () => { app.backDrawer(); }};
  return <div className="shipment-sheet">
    <ShipmentCard s={s} arrived={s.status === 'arrived'} expanded focusCopyId={focusCopyId}
      onDetail={rid => openDetail(app, rid, back)}
      onArtist={name => openArtistDrawer(app, name, {back})}/>
  </div>;
}
