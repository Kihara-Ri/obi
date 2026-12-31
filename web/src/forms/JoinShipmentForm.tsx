import {lotGroups} from '../core/stock-lots';
// 库存多选后「加入已有包裹」：选一个在途包裹，把所选海外库存专辑并入（运费与打包费总额不变，重新平摊）。
import {useAmountTransition} from '../hooks/useAmountTransition';
import {useState} from 'react';
import {api} from '../core/api';
import {dayText, yuan, shipMethod} from '../core/format';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import {AlbumLine} from '../components/AlbumLine';
import {FormMessage} from './form-feedback';
import {useFormSubmit} from './shared';

export function openJoinShipment(app: AppCtx, ids: string[]) {
  app.openDrawer({title: '加入已有包裹', asForm: true, content: <JoinShipmentForm ids={ids}/>});
}

function JoinShipmentForm({ids}: {ids: string[]}) {
  const app = useApp();
  const {error, saving, run} = useFormSubmit();
  const parcels = app.state.shipments.filter(s => s.status === 'transit');
  const [pick, setPick] = useState(parcels.length === 1 ? parcels[0].id : '');
  const rs = ids.map(app.rec).filter((r): r is NonNullable<typeof r> => !!r);
  const chosen = parcels.find(s => s.id === pick);
  const note = useAmountTransition<HTMLParagraphElement>(String(chosen?.ratePending));
  const shared = chosen?.ratePending ? null : Number(chosen?.cost ?? 0) + Number(chosen?.packing ?? 0) + Number(chosen?.duty ?? 0);
  const per = (n: number) => shared === null ? '待折算' : yuan(Number((shared / n).toFixed(2)));

  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    run(app, () => api('shipment-update', {id: pick, add: ids}));
  };

  return (
    <form id="ship-join-form" onSubmit={submit}>
      <div className="drawer-body">
        <p className="help">这 {rs.length} 张专辑并入所选在途包裹，状态变为「海外在途」。</p>
        {lotGroups(rs,'shipment').map(g => <AlbumLine key={g.id} r={g.representative} showCost={false} quantity={g.records.length}/>)}
        <div className="field form-section">
          <span className="field-label"><label>选择包裹</label></span>
          {parcels.length === 0 ? <p className="small-note">当前没有在途包裹。</p> : null}
          {parcels.map(s => (
            <button key={s.id} type="button" className={'join-parcel' + (s.id === pick ? ' active' : '')}
                    aria-pressed={s.id === pick} onClick={() => { setPick(s.id); app.setDrawerDirty(true); }}>
              <strong>{shipMethod(s.method)}</strong>
              <span>{dayText(s.date)}发货　{s.items.length} 张　运输合计 {s.ratePending ? '待折算' : yuan(Number(s.cost)+Number(s.packing || 0)+Number(s.duty || 0))}</span>
            </button>
          ))}
        </div>
        {chosen?.ratePending ? <p ref={note} className="small-note">折算后按张数均摊到成本。</p> : chosen ? <p ref={note} className="small-note">
          {Number(chosen.dutyOriginal ?? chosen.duty) ? "运输总额" : Number(chosen.packing || 0) ? '运费与打包费总额' : '总运费'}不变，重新平摊：每张 {per(chosen.items.length)} → {per(chosen.items.length + rs.length)}。
        </p> : null}
      </div>
      <div className="drawer-footer">
        <FormMessage error={error}/>
        <button type="button" onClick={() => app.backDrawer()}>取消</button>
        <button type="submit" className="primary" aria-busy={saving} disabled={saving || !chosen}>加入包裹</button>
      </div>
    </form>
  );
}
