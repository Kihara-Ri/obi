// 手动登记或更正上架资料。平台点选（历史上架 / 售出渠道 + 自定义），批量共用；
// 标记上架只选平台，商品链接留到「编辑上架信息」或由 Agent 回报时再补，按副本填写。
import {revealInput} from './revealInput';
import {useEffect, useRef, useState} from 'react';
import type {FormEvent} from 'react';
import {AlbumLine} from '../components/AlbumLine';
import {ShopMark} from '../components/ShopField';
import {Collapse} from '../components/ui';
import {prefs} from '../core/prefs';
import {api} from '../core/api';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import type {AlbumRecord} from '../types';
import {Field} from './fields';
import {FormMessage, useFormFeedback} from './form-feedback';
import {useFormSubmit} from './shared';

export function openListingForm(app: AppCtx, ids: string[], {edit = false, back}: {edit?: boolean; back?: string} = {}) {
  const records = ids.map(app.rec).filter(r => r !== undefined);
  if (!records.length || records.length !== ids.length) {
    app.toast('专辑已变更，请重新选择', 'err');
    return;
  }
  const multiple = records.length > 1;
  app.openDrawer({
    title: edit ? '编辑上架信息' : multiple ? '批量上架' : '标记上架',
    asForm: true, compact: !multiple, initialFocus: 'close',
    back: back ? {label: back, run: () => { app.backDrawer(); }} : undefined,
    content: <ListingForm records={records} edit={edit}/>,
  });
}

function ListingForm({records, edit}: {records: AlbumRecord[]; edit: boolean}) {
  const app = useApp();
  const {error, saving, run} = useFormSubmit();
  const feedback = useFormFeedback();
  const multiple = records.length > 1;
  const initialChannel = edit ? multiple ? '' : records[0].listingChannel ?? '' : prefs.get('listingChannel', '闲鱼');
  const [channel, setChannel] = useState(initialChannel);
  const [urls, setUrls] = useState(() => Object.fromEntries(records.map(r => [r.id, r.listingUrl ?? ''])));
  const edited = channel !== initialChannel || records.some(r => urls[r.id] !== (r.listingUrl ?? ''));
  useEffect(() => { app.setDrawerDirty(edited); }, [app.setDrawerDirty, edited]);

  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    if (saving || (edit && !edited)) return;
    const entries = records.map(r => ({id: r.id, revision: r.revision, url: urls[r.id],
      channel: multiple && !channel.trim() ? r.listingChannel ?? '' : channel}));
    if (!edit && channel.trim()) prefs.set('listingChannel', channel.trim());
    const success = edit ? '上架信息已保存' : multiple ? `已标记上架 ${records.length} 张` : '已标记上架';
    void run(app, () => api('listing/details', {mode: edit ? 'edit' : 'list', entries}), success, {backOnSave: edit});
  };

  return <form id="listing-form" onSubmit={submit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
    <div className="drawer-body">
      {feedback.feedback}
      {!multiple ? <AlbumLine r={records[0]} showCost={false}/> : null}
      <ChannelPicker value={channel} onValue={setChannel}/>
      {edit ? records.map(r => <div key={r.id} className="form-section">
        {multiple ? <AlbumLine r={r} showCost={false}/> : null}
        <Field label="商品链接" name={`listing-url-${r.id}`} type="url" inputMode="url" value={urls[r.id]}
               maxLength={2000} placeholder="选填" autoComplete="off" autoCapitalize="off" spellCheck={false}
               onChange={e => setUrls({...urls, [r.id]: e.target.value})}/>
      </div>) : multiple ? <div className="form-section">
        {records.map(r => <AlbumLine key={r.id} r={r} showCost={false}/>)}
      </div> : null}
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      <button type="button" onClick={() => app.backDrawer()}>取消</button>
      <button type="submit" className="primary" aria-busy={saving} disabled={saving || (edit && !edited)}>
        {edit ? '保存' : '确认上架'}
      </button>
    </div>
  </form>;
}

// 候选平台：已有上架平台与售出渠道按次数排序取前 6，闲鱼保底。
function listingChannels(app: AppCtx): string[] {
  const freq = new Map<string, number>([['闲鱼', 0]]);
  const add = (c?: string | null) => { const t = (c ?? '').trim(); if (t) freq.set(t, (freq.get(t) ?? 0) + 1); };
  app.state.records.forEach(r => add(r.listingChannel));
  app.state.sales.forEach(s => add(s.channel));
  return [...freq.keys()].sort((a, b) => freq.get(b)! - freq.get(a)! || a.localeCompare(b, 'zh')).slice(0, 6);
}

function ChannelPicker({value, onValue}: {value: string; onValue: (v: string) => void}) {
  const app = useApp();
  const hist = listingChannels(app);
  const [typing, setTyping] = useState(false);
  const custom = value && !hist.includes(value) ? value : '';
  const shown = Boolean(custom) && !typing;
  const last = useRef(custom);
  if (custom) last.current = custom;
  return <div className="form-section field">
    <label id="listing-channel-label">平台</label>
    <div className="shop-chips" role="group" aria-labelledby="listing-channel-label">
      {hist.map(c => <button type="button" key={c} className={`chip${value === c ? ' on' : ''}`} aria-pressed={value === c}
                             onClick={() => { setTyping(false); onValue(c); }}>
        <span className="shop-mark-inline" aria-hidden="true"><ShopMark name={c}/></span>{c}</button>)}
      {/* 自定义平台芯片常驻在槽里，宽度过渡展开 / 收起，旁边的 ＋ 顺势移动（AGENTS.md 红线 6） */}
      <span className={`chip-slot${shown ? ' is-open' : ''}`} inert={!shown}>
        <span className="chip-slot-inner"><button type="button" className="chip on" aria-pressed="true" onClick={e => revealInput(e.currentTarget.form!, '#f-listing-channel', () => setTyping(true))}>
          <span className="shop-mark-inline" aria-hidden="true"><ShopMark name={last.current}/></span>{last.current}</button></span>
      </span>
      <button type="button" className={`chip quiet${typing ? ' on' : ''}`} aria-label="自定义平台" aria-pressed={typing}
              onClick={e => revealInput(e.currentTarget.form!, '#f-listing-channel', () => setTyping(t => !t))}>＋</button>
    </div>
    <Collapse open={typing}>
      <Field label="其他平台" name="listing-channel" value={custom} maxLength={100} placeholder="输入平台名称"
             onChange={e => onValue(e.target.value)}/>
    </Collapse>
  </div>;
}
