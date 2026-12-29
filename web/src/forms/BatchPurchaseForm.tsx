// 批量采购复用原新增专辑核版表单；全部核对后一次事务入账。
import {useEffect, useRef, useState} from 'react';
import {api} from '../core/api';
import {batchBody, minor, moneyMinor, type BatchCommon, type BatchRow} from '../core/batch-purchases';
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
  const [entry,setEntry] = useState<{key:string; draft?:PurchaseDraft}|null>(null);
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
  const eligible = draftsOf(app.state.settings).filter(d=>!rows.some(r=>r.purchaseDraft===d.id));
  function start(draft?:PurchaseDraft) {
    if(draft && !rows.length) patch({currency:draft.currency, date:draft.date??common.date, location:draft.location??common.location,
      status:app.modules.circulation && draft.currency==='JPY'?'overseas':'domestic'});
    else if(draft && draft.currency !== common.currency) {setError('不同币种请另建批次');return;}
    if(!draft && !common.location.trim()) {setError('请先填写整单购买渠道');return;}
    setEntry({key:crypto.randomUUID(),draft}); setError('');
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
      if(result.ids?.length!==rows.length) throw new Error('回执数量不一致，请核对账本');
      app.closeDrawer(true); app.toast('已批量入库 '+result.ids.length+' 张'); await app.refresh();
    } catch(e) {
      setError((e as Error).message);
      const status=(e as {status?:number}).status;
      if(status===400 || status===422) {requested.current=null;setUncertain(false);}
      else setUncertain(true);
    } finally {setSaving(false);}
  }
  if(entry) return <RecordForm key={entry.key} draft={entry.draft} batch={{common,collect:row=>{
    rowKeys.current.set(row,crypto.randomUUID());setRows(r=>[...r,row]);setEntry(null);app.setDrawerDirty(true);
  },cancel:()=>{if(confirm('放弃当前这张的未保存编辑？'))setEntry(null);}}}/>;
  const amount=(key:'postage'|'coupon'|'fees',label:string)=> <MoneyRow label={label} id={'batch-'+key} name={key}
      min="0" step={key==='fees' || common.currency==='CNY' ? "0.01" : "1"} integer={key!=='fees'&&common.currency==='JPY'} value={common[key]} onValue={v=>patch({[key]:v})}/>;
  return <form noValidate onSubmit={e=>{e.preventDefault();void save();}}>
    <div className="drawer-body" inert={saving||uncertain}>
      <h3 className="section-title form-group-title">整单购买信息</h3>
      <div className="row-group">
        <div className="row"><label>币种</label><div className="row-value"><fieldset disabled={rows.length>0}><Seg ariaLabel="币种"
          options={[{value:'JPY',label:'日元'},{value:'CNY',label:'人民币'}]} value={common.currency} onValue={v=>patch({currency:v as Currency,postage:'0',coupon:'0'})}/></fieldset></div></div>
        <div className="row"><label htmlFor="batch-date">买入日期</label><div className="row-value"><input id="batch-date" type="date" value={common.date} onChange={e=>patch({date:e.target.value})}/></div></div>
        <ShopField value={common.location} records={app.state.records} defaultShop="" onChange={location=>patch({location})}/>
        <div className="row"><label htmlFor="batch-order">订单号（选填）</label><div className="row-value"><input id="batch-order" value={common.order} onChange={e=>patch({order:e.target.value})}/></div></div>
        {app.modules.circulation&&<div className="row"><label>入库位置</label><div className="row-value"><Seg ariaLabel="入库位置" value={common.status} options={[{value:'overseas',label:'海外库存'},{value:'domestic',label:'国内库存'}]} onValue={v=>patch({status:v as Status})}/></div></div>}
        {amount('coupon','整单优惠（原币）')}{amount('postage','整单运费（原币）')}{amount('fees','整单额外费用（人民币）')}
      </div>
      <p className="row-note">按实体唱片张数等额分摊，尾差按加入顺序分配。</p>
      <h3 className="section-title form-group-title">已核对 · {rows.length} 张</h3>
      <div className="row-group">{rows.map((r,i)=><div className="row" key={rowKeys.current.get(r)}><div><b>{String(r.title)}</b><p className="row-note">{String(r.artist)}</p>
        <MoneyRow label="单价" id={'batch-price-'+i} name={'price-'+i} min="0" integer={common.currency==='JPY'} zeroOnEmpty={false} value={String(r.price)} onValue={v=>updatePrice(r,v)}/>
        {prepared&&<p className="row-note">优惠 {prepared.items[i].coupon} / 运费 {prepared.items[i].buyPostage} / 实付 {moneyMinor(minor(prepared.items[i].price,common.currency)+minor(prepared.items[i].buyPostage,common.currency)-minor(prepared.items[i].coupon,common.currency),common.currency)}</p>}</div><button type="button" className="quiet" aria-label={'移除 '+String(r.title)} onClick={()=>setRows(a=>a.filter((_,j)=>j!==i))}>移除</button></div>)}
        <button type="button" className="quiet" onClick={()=>start()}>＋ 添加一张专辑</button></div>
      <Collapse open={eligible.length>0}><h3 className="section-title form-group-title">从待确认买入加入</h3><div className="row-group">
        {eligible.map(d=><div className="row" key={d.id}><div><b>{d.title}</b><p className="row-note">{d.artist} · {draftPrice(d)}</p></div><button type="button" className="quiet" onClick={()=>start(d)}>核对并加入</button></div>)}</div></Collapse>
      {totals!==null&& <div className="preview"><b>实付合计 {moneyMinor(totals,common.currency)} {common.currency}</b><p>额外费用另计人民币，确认全部唱片及金额后入库。</p></div>}
    </div>
    <div className="drawer-footer"><FormMessage error={error||issue}/><button type="button" disabled={saving||uncertain} onClick={()=>app.backDrawer()}>取消</button>
    <button type="submit" className="primary" disabled={!prepared||saving}>{saving?'正在保存…':uncertain?'核对并重试同一笔':'批量入库 '+rows.length+' 张'}</button></div>
  </form>;
}
