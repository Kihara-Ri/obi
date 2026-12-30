// 编辑买入信息（管理页的二级表单）：买入金额 / 币种 / 买入运费 / 优惠 / 日期 / 额外费用 / 购买渠道。
// 分工：「管理」只管钱，「编辑专辑」只管元数据——买入金额从编辑表单搬到这里。
// 只提交这五个字段；其余资料以服务端当前记录为准（revision 乐观锁），照片等不受影响。
// 金额 / 日期 / 渠道必填（口径见 core/record-requirements）：底栏「还差 N 项」，补齐才能保存。
import {revealInput} from './revealInput';
import {useEffect, useRef, useState} from 'react';
import {api} from '../core/api';
import {prefs} from '../core/prefs';
import {useApp} from '../state/AppContext';
import type {AlbumRecord} from '../types';
import type {AppCtx} from '../state/AppContext';
import {ShopField} from '../components/ShopField';
import {NeedChips} from '../components/NeedChips/NeedChips';
import {purchaseNeeds} from '../core/record-requirements';
import {FormMessage} from './form-feedback';
import {focusNeed} from './focusNeed';
import {useFormSubmit} from './shared';
import {initialValues, type FormCtx, type RecordValues} from './record/context';
import {MoneySection} from './record/MoneySection';
import {useCostPreview} from './record/useCostPreview';
import {moneyChanged} from './record/buildPayload';

export function openPurchaseForm(app: AppCtx, id: string, fromDetail = false) {
  const open = () => app.openDrawer({title: '编辑买入信息', asForm: true, content: <PurchaseForm id={id}/>,
    back: {label: fromDetail ? '返回专辑详情' : '返回管理', run: () => { app.backDrawer(); }}});
  const record = fromDetail && app.rec(id);
  const needs = record ? purchaseNeeds(initialValues(record, null)) : [];
  if (needs.length === 1 && needs[0].key === 'price') revealInput(document, '#purchase-form #f-price', open);
  else open();
}

export function PurchaseForm({id}: {id: string}) {
  const app = useApp();
  const r = app.rec(id);
  const {error, saving, run, setError} = useFormSubmit();
  const base = useRef<Partial<AlbumRecord>>(r ?? {});
  const [v, setV] = useState<RecordValues>(() => initialValues(base.current, null));
  const live = useRef(v); live.current = v;
  const formRef = useRef<HTMLFormElement>(null);
  const dirty = () => app.setDrawerDirty(true);
  const ctx: FormCtx = {v, setV, live, base, dirty, formRef, set: patch => setV(prev => ({...prev, ...patch}))};
  const opened = base.current;
  const price0 = opened.currency === 'JPY' && opened.price !== '' ? String(Math.round(Number(opened.price))) : (opened.price || '');
  const sameMoney = v.price === price0 && v.currency === opened.currency && v.date === opened.date && !moneyChanged(opened, v);
  const preview = useCostPreview(v, true, sameMoney ? opened.actual || '' : '');
  const shipItem = (() => {
    const s = r?.shipmentId ? app.state.shipments.find(x => x.id === r.shipmentId) : undefined;
    return s && s.currency === 'JPY' ? s.items.find(i => i.recordId === id) : undefined;
  })();

  const sign = () => JSON.stringify([v.price, v.currency, v.date, v.fees, v.location, v.buyPostage, v.coupon]);
  const pristine = useRef(sign());
  const edited = sign() !== pristine.current;
  useEffect(() => { app.setDrawerDirty(edited); }, [edited]);
  if (!r) return null;
  const needs = purchaseNeeds(v);
  const goTo = (key: string) => focusNeed(formRef.current, needs.find(n => n.key === key)?.anchor ?? '');

  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    setError('');
    if (needs.length) { goTo(needs[0].key); return; }
    const o = base.current;
    const openedPrice = o.currency === 'JPY' && o.price !== '' ? String(Math.round(Number(o.price))) : (o.price || '');
    const payload: Record<string, unknown> = {
      id, revision: r.revision, price: v.price, currency: v.currency, date: v.date, fees: v.fees, location: v.location,
      buyPostage: v.buyPostage, coupon: v.coupon,
    };
    // 金额 / 币种 / 日期变了，原先登记的实际人民币支出就不再对应，清空后按当日汇率重算
    if (v.price !== openedPrice || v.currency !== o.currency || v.date !== o.date || moneyChanged(o, v)) payload.actual = '';
    run(app, async () => {
      await api('records', payload);
      prefs.set('location', v.location);
      prefs.set('currency', v.currency);
    }, '买入信息已保存', {backOnSave: true});
  };

  return (
    <form id="purchase-form" ref={formRef} onSubmit={submit} noValidate>
      <div className="drawer-body">
        <h3 className="section-title form-group-title">{r.title}</h3>
        <div className="row-group">
          <MoneySection ctx={ctx} preview={preview} shipItem={shipItem}/>
          <ShopField value={v.location} records={app.state.records} defaultShop={prefs.get('location', '')}
                     onChange={val => { ctx.set({location: val}); dirty(); }}/>
        </div>
      </div>
      <div className="drawer-footer">
        <NeedChips id="purchase-needs" items={needs} onPick={goTo}/>
        <FormMessage error={error}/>
        <button type="button" onClick={() => { setError(''); app.backDrawer(); }}>取消</button>
        <button type="submit" className={'primary' + (needs.length ? ' is-waiting' : '')} aria-busy={saving}
          aria-describedby={needs.length ? 'purchase-needs' : undefined} disabled={saving || !edited}>保存</button>
      </div>
    </form>
  );
}
