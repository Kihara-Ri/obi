import {lotGroups} from '../core/stock-lots';
// 打包运输表单（海外库存多选）；编辑包裹见 ShipmentEditForm。
// 运输方式=日本邮政个人国际邮件全方案；费用行组见 shipShared.ShipMoneyRows（默认日元、记住上次币种），
// 日元按发货日汇率折算人民币后均摊（服务端折算，见 storage.to_cny）。
// 打包费（2026-12-03）与运费同币种，同样按张数平摊进每张成本。
import {useAmountTransition} from '../hooks/useAmountTransition';
import {useState} from 'react';
import {api} from '../core/api';
import {today, yuan} from '../core/format';
import {avgTransitDays} from '../core/ledger';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import type {Currency} from '../types';
import {TextareaField} from './fields';
import {prefs} from '../core/prefs';
import {AlbumLine} from '../components/AlbumLine';
import {FormMessage, useFormFeedback} from './form-feedback';
import {useFormSubmit, useRate} from './shared';
import {JP_METHODS, costLineText, ShipCostLine, SHIP_CURRENCY_PREF, ShipMoneyRows, needsRate, shipCny} from './shipShared';

export function openShipForm(app: AppCtx, ids: string[]) {
  app.openDrawer({title: '打包运输', asForm: true, content: <ShipForm ids={ids}/>});
}

function ShipForm({ids}: {ids: string[]}) {
  const app = useApp();
  const {error, saving, run} = useFormSubmit();
  const feedback = useFormFeedback();
  const [v, setV] = useState({method: JP_METHODS[0].value, date: today(), currency: (prefs.get(SHIP_CURRENCY_PREF, 'JPY') === 'CNY' ? 'CNY' : 'JPY') as Currency, cost: '', packing: '0', packingCurrency: (prefs.get(SHIP_CURRENCY_PREF, 'JPY') === 'CNY' ? 'CNY' : 'JPY') as Currency, duty: '0', dutyCurrency: 'CNY' as Currency, note: ''});
  const set = (patch: Partial<typeof v>) => { setV(prev => ({...prev, ...patch})); app.setDrawerDirty(true); };
  const rs = ids.map(app.rec).filter((r): r is NonNullable<typeof r> => !!r);
  const rateInfo = useRate(v.date, needsRate(v));
  const rate = rateInfo.rate;
  const cny = shipCny(v.currency, v.cost, rate);
  const packCny = shipCny(v.packingCurrency, v.packing || '0', rate);
  const dutyCny = shipCny(v.dutyCurrency, v.duty || '0', rate);
  const hasYen = v.currency === 'JPY' || needsRate(v);
  const estimate = cny === null || packCny === null || dutyCny === null ? null
    : [cny, packCny, dutyCny].reduce((a,b) => a + Number(b.toFixed(2)), 0);
  const share = estimate === null ? null : estimate / rs.length;
  const future = rateInfo.quote?.status === 'future';
  const preview = useAmountTransition<HTMLDivElement>([future, v.cost, v.packing, v.duty, share].join('/'));
  const days = avgTransitDays(app.state.shipments);

  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    prefs.set(SHIP_CURRENCY_PREF, v.currency);
    run(app, () => api('shipments', {...v, ids}));
  };

  return (
    <form id="ship-form" onSubmit={submit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
      <div className="drawer-body">
        {feedback.feedback}
        <p className="help">这 {rs.length} 张专辑打包为一趟运输，状态变为「海外在途」{days !== null ? `，按往期平均约 ${days} 天签收` : ''}。</p>
        {lotGroups(rs,'shipment').map(g => <AlbumLine key={g.id} r={g.representative} showCost={false} quantity={g.records.length}/>)}
        <ShipMoneyRows prefix="ship" v={v} set={set}/>
        <ShipCostLine pending={future} show={hasYen} text={costLineText('JPY', v.cost, rate, estimate, rateInfo.quote)}/>
        <TextareaField label="备注" name="ship-note" className="form-section" value={v.note} onChange={val => set({note: val})}/>
        <div className="preview" ref={preview}>
          <strong>{rs.length} 张 · {Number(v.duty) || Number(v.packing) ? '运输合计' : '运费'} {estimate === null
            ? [v.cost + (v.currency === 'JPY' ? ' 円' : ' 元'), Number(v.packing) ? v.packing + (v.packingCurrency === 'JPY' ? ' 円' : ' 元') : '',
              Number(v.duty) ? v.duty + (v.dutyCurrency === 'JPY' ? ' 円' : ' 元') : ''].filter(Boolean).join(' + ') : yuan(estimate)}</strong>
          <p>{future ? '折算后按张数均摊到成本。' : share === null ? '待费用确定后按张数分摊。' : share === 0 ? '未填运费则不增加成本。'
            : `${Number(v.duty) ? '运输费用' : Number(v.packing) ? '运费与打包费' : '运费'}均摊到每张成本：+${yuan(Number(share.toFixed(2)))}，签收前可撤销或修改。`}</p>
        </div>
      </div>
      <div className="drawer-footer">
        <FormMessage error={error}/>
        <button type="button" onClick={() => app.backDrawer()}>取消</button>
        <button type="submit" className="primary" aria-busy={saving} disabled={saving}>创建运输</button>
      </div>
    </form>
  );
}
