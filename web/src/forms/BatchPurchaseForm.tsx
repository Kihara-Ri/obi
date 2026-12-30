// 批量采购复用原新增专辑核版表单；全部核对后一次事务入账。
import {useEffect, useRef, useState} from 'react';
import {api} from '../core/api';
import {batchBody, batchQuantity, batchCount, batchDraftIds, minor, moneyMinor, type BatchCommon, type BatchRow} from '../core/batch-purchases';
import {draftsOf, draftPrice, type PurchaseDraft} from '../core/purchase-drafts';
import {today} from '../core/format';
import {prefs} from '../core/prefs';
import type {Currency, Status} from '../types';
import {useApp, type AppCtx} from '../state/AppContext';
import {Seg} from '../components/ui/Seg';
import {ShopField} from '../components/ShopField';
import {MoneyRow} from './fields';
import {RecordForm} from './RecordForm';
import {FormMessage} from './form-feedback';
import {Collapse} from '../components/ui/Collapse';

export function openBatchPurchase(app: AppCtx) {
  app.openDrawer({title:'批量采购', asForm:true, content:<BatchPurchaseForm/>});
}
export function BatchPurchaseForm() {
  const app = useApp();
  const [common, setCommon] = useState<BatchCommon>(() => ({currency:prefs.get('currency','JPY') as Currency,
    date:today(), location:prefs.get('location',''), status:app.modules.circulation?'overseas':'domestic',
    order:'', postage:'0', coupon:'0', fees:'0'}));
  const [rows,setRows] = useState<BatchRow[]>([]);
  const rowKeys = useRef(new WeakMap<BatchRow,string>());
  const [entry,setEntry] = useState<{key:string; draft?:PurchaseDraft; siblings?:PurchaseDraft[]}|null>(null);
  const [error,setError] = useState('');
  const [saving,setSaving] = useState(false);
  const requested = useRef<{key:string; body:ReturnType<typeof batchBody>}|null>(null);
  const [uncertain,setUncertain] = useState(false);
  const patch = (p:Partial<BatchCommon>) => setCommon(c=>({...c,...p}));
  useEffect(()=>{if(!entry) app.setDrawerDirty(rows.length > 0 || !!common.order);},[entry,rows,common.order]);
  const updatePrice=(row:BatchRow, price:string)=>{
    const next={...row,price};rowKeys.current.set(next,rowKeys.current.get(row)!);
    setRows(old=>old.map(r=>r===row?next:r));
  };
  const eligible = draftsOf(app.state.settings).filter(d=>!rows.some(r=>batchDraftIds(r).includes(d.id)));
  const same=(a:PurchaseDraft,b:PurchaseDraft)=>['artist','title','currency','price','date','location','condition','barcode','catalogNumber','buyPostage','wantedItemId'].every(k=>a[k as keyof PurchaseDraft]===b[k as keyof PurchaseDraft]);
  const draftNote=(d:PurchaseDraft)=>[d.condition ? '品相：'+d.condition:'',d.note??'',d.url??''].filter(Boolean).join('\n');
  const count=batchCount(rows);
  const adjust=(row:BatchRow, by:number)=>{
    const q=batchQuantity(row)+by;if(q<1||count+by>500)return;
    const next={...row,_quantity:q};rowKeys.current.set(next,rowKeys.current.get(row)!);
    setRows(old=>old.map(r=>r===row?next:r));
  };
  function start(draft?:PurchaseDraft, siblings?:PurchaseDraft[]) {
    if(draft && !rows.length) patch({currency:draft.currency, date:draft.date??common.date, location:draft.location??common.location,
      status:app.modules.circulation && draft.currency==='JPY'?'overseas':'domestic'});
    else if(draft && draft.currency !== common.currency) {setError('不同币种请另建批次');return;}
    if(!draft && !common.location.trim()) {setError('请先填写整单购买渠道');return;}
    setEntry({key:crypto.randomUUID(),draft,siblings}); setError('');
  }
  let prepared: ReturnType<typeof batchBody>|null=null, issue='';
  try {if(rows.length) prepared=batchBody(rows,common);} catch(e){issue=String((e as Error).message);}
  const totals = prepared ? prepared.items.reduce((s,r)=>s+minor(r.price,common.currency)+minor(r.buyPostage,common.currency)-minor(r.coupon,common.currency),0):null;
  async function save() {
    if(!prepared || saving) return;
    const request=requested.current??{key:crypto.randomUUID(),body:prepared}; requested.current=request;
    setSaving(true);setError('');
    try {
      const result=await api<{ids:string[]}>('records',request.body,{operationId:request.key});
      if(result.ids?.length!==count) throw new Error('回执数量不一致，请核对账本');
      prefs.set('location',common.location.trim());prefs.set('currency',common.currency);
      app.closeDrawer(true); app.toast('已批量入库 '+result.ids.length+' 张'); await app.refresh();
    } catch(e) {
      setError((e as Error).message);
      const status=(e as {status?:number}).status;
      if(status===400 || status===422) {requested.current=null;setUncertain(false);}
      else setUncertain(true);
    } finally {setSaving(false);}
  }
  if(entry) return <RecordForm key={entry.key} draft={entry.draft} batch={{common,collect:row=>{
    const lot=crypto.randomUUID();
    const next={...row,_lot:lot,_quantity:1+(entry.siblings?.length??0),_siblings:entry.siblings?.map(d=>({id:d.id,note:draftNote(d)}))??[]};
    rowKeys.current.set(next,lot);setRows(r=>[...r,next]);setEntry(null);app.setDrawerDirty(true);
  },cancel:()=>{if(confirm('放弃当前这张的未保存编辑？'))setEntry(null);}}}/>;
  const amount=(key:'postage'|'coupon'|'fees',label:string)=> <MoneyRow label={label} id={'batch-'+key} name={key}
      min="0" step={key==='fees' || common.currency==='CNY' ? "0.01" : "1"} integer={key!=='fees'&&common.currency==='JPY'} value={common[key]} onValue={v=>patch({[key]:v})}
      exchange={key==='fees'?'CNY':common.currency} day={common.date} inputMode={key!=='fees'&&common.currency==='JPY'?'numeric':'decimal'}/>;
  return <form noValidate onSubmit={e=>{e.preventDefault();void save();}}>
    <div className="drawer-body" inert={saving||uncertain}>
      <h3 className="section-title form-group-title">整单购买信息</h3>
      <div className="row-group">
        <div className="row"><label>币种</label><div className="row-value"><Seg disabled={rows.length>0} ariaLabel="币种"
          options={[{value:'JPY',label:'日元'},{value:'CNY',label:'人民币'}]} value={common.currency} onValue={v=>patch({currency:v as Currency,postage:'0',coupon:'0'})}/></div></div>
        <div className="row"><label htmlFor="batch-date">买入日期</label><div className="row-value"><input id="batch-date" type="date" value={common.date} onChange={e=>patch({date:e.target.value})}/></div></div>
        <ShopField value={common.location} records={app.state.records} defaultShop={prefs.get('location','')} onChange={location=>patch({location})}/>
        <div className="row"><label htmlFor="batch-order">订单号（选填）</label><div className="row-value"><input id="batch-order" value={common.order} onChange={e=>patch({order:e.target.value})}/></div></div>
        {app.modules.circulation&&<div className="row"><label>入库位置</label><div className="row-value"><Seg ariaLabel="入库位置" value={common.status} options={[{value:'overseas',label:'海外库存'},{value:'domestic',label:'国内库存'}]} onValue={v=>patch({status:v as Status})}/></div></div>}
        {amount('coupon','整单优惠')}{amount('postage','整单运费')}{amount('fees','整单额外费用')}
      </div>
      <p className="row-note">按实体唱片张数等额分摊，尾差按加入顺序分配。</p>
      <h3 className="section-title form-group-title">已核对 · {count} 张</h3>
      <div className="row-group">{rows.map((r,i)=><div className="row" key={rowKeys.current.get(r)}><div><b>{String(r.title)}</b><p className="row-note">{String(r.artist)}</p>
        <div className="row-value"><span>数量 {batchQuantity(r)} 张</span>{!r.purchaseDraft&&<><button type="button" className="quiet" aria-label="减少数量" disabled={batchQuantity(r)<=1} onClick={()=>adjust(r,-1)}>−</button><button type="button" className="quiet" aria-label="增加数量" disabled={count>=500} onClick={()=>adjust(r,1)}>＋</button></>}</div>
        <MoneyRow label="单价" id={'batch-price-'+i} name={'price-'+i} min="0" integer={common.currency==='JPY'} inputMode={common.currency==='JPY'?'numeric':'decimal'} zeroOnEmpty={false} placeholder="必填，0 也可" exchange={common.currency} day={common.date} value={String(r.price)} onValue={v=>updatePrice(r,v)}/>
        {prepared&&<p className="row-note">本组实付 {moneyMinor(prepared.items.slice(batchCount(rows.slice(0,i)),batchCount(rows.slice(0,i+1))).reduce((s,x)=>s+minor(x.price,common.currency)+minor(x.buyPostage,common.currency)-minor(x.coupon,common.currency),0),common.currency)}</p>}</div><button type="button" className="quiet" aria-label={'移除 '+String(r.title)} onClick={()=>setRows(a=>a.filter((_,j)=>j!==i))}>移除</button></div>)}
        <button type="button" className="quiet" onClick={()=>start()}>＋ 添加一张专辑</button></div>
      <Collapse open={eligible.length>0}><h3 className="section-title form-group-title">从待确认买入加入</h3><div className="row-group">
        {eligible.filter((d,i)=>!eligible.slice(0,i).some(e=>same(d,e))).map(d=><div className="row" key={d.id}><div><b>{d.title}</b><p className="row-note">{d.artist} · {draftPrice(d)}</p></div><div><button type="button" className="quiet" onClick={()=>start(d)}>核对并加入</button>
        {eligible.filter(e=>e.id!==d.id&&same(d,e)).length>0&&<button type="button" className="quiet" onClick={()=>{if(confirm('确认这些实物版本、品相、单价完全一致？'))start(d,eligible.filter(e=>e.id!==d.id&&same(d,e)));}}>核对同款 ×{eligible.filter(e=>same(d,e)).length}</button>}</div></div>)}</div></Collapse>
      {totals!==null&& <div className="preview"><b>实付合计 {moneyMinor(totals,common.currency)} {common.currency}</b><p>额外费用另计人民币，确认全部唱片及金额后入库。</p></div>}
    </div>
    <div className="drawer-footer"><FormMessage error={error||issue}/><button type="button" disabled={saving||uncertain} onClick={()=>app.backDrawer()}>取消</button>
    <button type="submit" className="primary" disabled={!prepared||saving}>{saving?'正在保存…':uncertain?'核对并重试同一笔':'批量入库 '+count+' 张'}</button></div>
  </form>;
}
