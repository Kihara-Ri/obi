import {lotGroups,selectLotQuantity} from '../core/stock-lots';
// 编辑在途包裹：改运输方式 / 运费 / 打包费 / 日期 / 备注，并可移出或添加专辑（总运费与打包费不变、按新张数重新平摊）。
import {useEffect, useRef, useState} from 'react';
import {api} from '../core/api';
import {yuan} from '../core/format';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import type {Currency} from '../types';
import {TextareaField} from './fields';
import {AlbumLine} from '../components/AlbumLine';
import {FormMessage, useFormFeedback} from './form-feedback';
import {useFormSubmit, useRate} from './shared';
import {costLineText, ShipCostLine, ShipMoneyRows, needsRate, shipCny} from './shipShared';

export function openShipmentEdit(app: AppCtx, id: string) {
  app.openDrawer({title: '编辑包裹', asForm: true, content: <ShipmentEditForm id={id}/>});
}

function ShipmentEditForm({id}: {id: string}) {
  const app = useApp();
  const s = app.state.shipments.find(x => x.id === id);
  const {error, saving, run} = useFormSubmit();
  const feedback = useFormFeedback();
  const [v, setV] = useState(() => s ? {
      method: s.method, date: s.date,
      currency: (s.currency || 'CNY') as Currency,
      cost: s.currency === 'JPY' && s.costOriginal ? String(Math.round(Number(s.costOriginal))) : s.cost ?? s.costOriginal ?? '',
      packingCurrency: s.packingCurrency || s.currency || 'CNY' as Currency,
      dutyCurrency: s.dutyCurrency || 'CNY' as Currency,
      duty: s.dutyCurrency === 'JPY' ? String(Number(s.dutyOriginal || 0)) : s.duty ?? s.dutyOriginal ?? '0',
      packing: (s.packingCurrency || s.currency) === 'JPY' ? String(Math.round(Number(s.packingOriginal || 0))) : s.packing ?? s.packingOriginal ?? '0',
      note: s.note,
    }
    : {method: '', date: '', currency: 'CNY' as Currency, cost: '', packing: '0', packingCurrency: 'JPY' as Currency, duty: '0', dutyCurrency: 'CNY' as Currency, note: ''});
  // 增减专辑：移出的包内专辑 id、新加入的海外库存 id；总运费不变，按新张数重新平摊
  const [removed, setRemoved] = useState<string[]>([]);
  const [added, setAdded] = useState<string[]>([]);
  const [picking, setPicking] = useState(false);
  const set = (patch: Partial<typeof v>) => { setV(prev => ({...prev, ...patch})); app.setDrawerDirty(true); };
  const toggle = (list: string[], setList: (l: string[]) => void, rid: string) =>
    setList(list.includes(rid) ? list.filter(x => x !== rid) : [...list, rid]);
  // 与打开时快照比对：没改动或改回原值时按钮置灰
  const pristine = useRef(JSON.stringify(v));
  const itemsEdited = removed.length > 0 || added.length > 0;
  const edited = JSON.stringify(v) !== pristine.current || itemsEdited;
  useEffect(() => { app.setDrawerDirty(edited); }, [edited]);
  const o0 = JSON.parse(pristine.current) as typeof v;
  const moneyEdited = v.cost !== o0.cost || v.packing !== o0.packing || v.currency !== o0.currency
    || v.packingCurrency !== o0.packingCurrency || v.duty !== o0.duty || v.dutyCurrency !== o0.dutyCurrency;
  const repricing = moneyEdited || needsRate(v) && v.date !== o0.date;
  const keepYen = s && !s.ratePending && v.date === o0.date &&
    ([['cost','currency'], ['packing','packingCurrency'], ['duty','dutyCurrency']] as const)
      .every(([k,u]) => v[u] !== 'JPY' || !Number(v[k]) || (v[u] === o0[u] && Number(v[k]) === Number(o0[k])));
  const rateInfo = useRate(v.date, needsRate(v) && repricing && !keepYen);
  const basis = repricing && !keepYen ? rateInfo.quote : s?.rateQuote;
  const waiting = Boolean(s?.ratePending && needsRate(v) && v.date === s.date
    && (!basis?.rate || (basis.provisional && basis.quoteDate !== v.date)));
  const rate = waiting || basis?.rate == null ? null : Number(basis.rate);
  const cny = keepYen && v.currency === 'JPY' && Number(v.cost) ? Number(s.cost) : shipCny(v.currency, v.cost, rate);
  const packCny = keepYen && v.packingCurrency === 'JPY' && Number(v.packing) ? Number(s.packing) : shipCny(v.packingCurrency, v.packing || '0', rate);
  const dutyCny = keepYen && v.dutyCurrency === 'JPY' && Number(v.duty) ? Number(s.duty) : shipCny(v.dutyCurrency, v.duty || '0', rate);
  const hasYen = v.currency === 'JPY' || needsRate(v);
  const estimate = cny === null || packCny === null || dutyCny === null ? null
    : [cny, packCny, dutyCny].reduce((a,b) => a + Number(b.toFixed(2)), 0);
  if (!s) return null;

  const transit = s.status === 'transit';
  const inPack = s.items.map(i => app.rec(i.recordId)).filter((r): r is NonNullable<typeof r> => !!r);
  const candidates = app.state.records.filter(r => r.status === 'overseas');
  const count = s.items.length - removed.length + added.length;
  const stored = s.ratePending ? null : Number(s.cost) + Number(s.packing || 0) + Number(s.duty || 0);
  const total = !repricing ? stored : estimate;
  const before = stored === null ? null : stored / s.items.length;
  const after = total === null || count === 0 ? null : total / count;

  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    // 只在金额或币种改过时带上费用；仅增减专辑时沿用原总额，不按当日汇率重算
    const money = moneyEdited ? {cost: v.cost, packing: v.packing || '0', currency: v.currency, packingCurrency: v.packingCurrency, duty: v.duty, dutyCurrency: v.dutyCurrency} : {};
    run(app, () => api('shipment-update', {id, method: v.method, date: v.date, note: v.note, ...money,
      ...(removed.length ? {remove: removed} : {}), ...(added.length ? {add: added} : {})}));
  };

  return (
    <form id="ship-edit-form" onSubmit={submit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
      <div className="drawer-body">
        {feedback.feedback}
        <ShipMoneyRows prefix="edit" v={v} set={set}/>
        <ShipCostLine show={hasYen} pending={waiting || basis?.status === 'future'}
                      text={waiting ? '已记日元，待发货日汇率公布后自动折算'
                        : !repricing && !basis ? `已记录折合成本 ${yuan(stored)}`
                        : costLineText('JPY', v.cost, rate, total, basis)}/>
        <TextareaField label="备注" name="edit-note" className="form-section" value={v.note} onChange={val => set({note: val})}/>
        <section className="form-section ship-items">
          <div className="field-label"><label>包内专辑 · {count} 张</label></div>
          {lotGroups(inPack,'shipment').map(g=>{
            const r=g.representative, ids=g.records.map(x=>x.id), kept=ids.filter(id=>!removed.includes(id)).length;
            return <div key={g.id} className={'ship-item'+(kept===0?' removed':'')}>
              <AlbumLine r={r} showCost={false} quantity={ids.length}/>
              {transit&&(ids.length>1?<QuantitySelect label="保留" count={kept} total={ids.length}
                change={n=>setRemoved([...selectLotQuantity(new Set(removed),ids,ids.length-n)])}/>:<button type="button" className="ghost" aria-label={removed.includes(r.id)?`保留 ${r.title}`:`移出 ${r.title}`}
                onClick={()=>toggle(removed,setRemoved,r.id)}>{removed.includes(r.id)?'保留':'移出'}</button>)}
            </div>;
          })}
          {lotGroups(added.map(id=>app.rec(id)).filter((r):r is NonNullable<typeof r>=>!!r),'shipment').map(g=>{
            const r=g.representative,ids=g.records.map(x=>x.id);
            return <div key={g.id} className="ship-item added">
              <AlbumLine r={r} showCost={false} quantity={ids.length}/>
              {ids.length>1?<QuantitySelect label="加入" count={ids.length} total={ids.length}
                change={n=>setAdded([...selectLotQuantity(new Set(added),ids,n)])}/>:<button type="button" className="ghost" aria-label={`取消添加 ${r.title}`} onClick={()=>toggle(added,setAdded,r.id)}>取消</button>}
            </div>;
          })}
          {transit && <button type="button" className="ghost ship-add" aria-expanded={picking}
                              onClick={() => setPicking(p => !p)}>{picking ? '收起' : '＋ 添加专辑'}</button>}
          {transit && picking && (candidates.length === 0 ? <p className="small-note">海外库存里没有可加入的专辑。</p>
            : lotGroups(candidates,'inventory',id=>!!app.holder(id)).map(g=>{
              const r=g.representative,ids=g.records.map(x=>x.id);
              return ids.length>1?<div key={g.id} className="ship-item pick">
                <AlbumLine r={r} showCost={false} quantity={ids.length}/>
                <QuantitySelect label="加入" count={ids.filter(id=>added.includes(id)).length} total={ids.length}
                  change={n=>setAdded([...selectLotQuantity(new Set(added),ids,n)])}/>
              </div>:<label key={r.id} className="ship-item pick">
                <input type="checkbox" checked={added.includes(r.id)} onChange={()=>toggle(added,setAdded,r.id)}/>
                <AlbumLine r={r} showCost={false}/>
              </label>;
            }))}
          {!transit && <p className="small-note">已签收的包裹不能增减专辑；需要时先回滚签收。</p>}
        </section>
        <p className="small-note">
          {before === null || basis?.status === 'future' ? '折算后按张数均摊到成本。' : (itemsEdited || repricing) && after !== null
            ? `${repricing ? '重算运输费用后' : '运输费用总额不变，重新平摊'}：每张 ${yuan(Number(before.toFixed(2)))} → ${yuan(Number(after.toFixed(2)))}，保存后各张成本随之调整。`
            : `修改运费、打包费、关税或日元发货日期会重算成本分摊（当前每张 ${yuan(Number(before.toFixed(2)))}）。`}
        </p>
      </div>
      <div className="drawer-footer">
        <FormMessage error={error}/>
        <button type="button" onClick={() => app.backDrawer()}>取消</button>
        <button type="submit" className="primary" aria-busy={saving} disabled={saving || !edited || count === 0}>保存修改</button>
      </div>
    </form>
  );
}


function QuantitySelect({label,count,total,change}:{label:string;count:number;total:number;change:(n:number)=>void}){
  return <label>{label} <select aria-label={label+'数量'} value={count} onChange={e=>change(Number(e.target.value))}>
    {Array.from({length:total+1},(_,n)=><option key={n} value={n}>{n===total?`全部 ${n} 张`:`${n} 张`}</option>)}
  </select></label>;
}
