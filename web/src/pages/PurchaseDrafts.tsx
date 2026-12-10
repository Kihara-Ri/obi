// 库存页「待确认买入」：Agent 经 MCP draft_purchase 记下的草稿。点「核对入账」打开添加专辑表单（带入草稿），
// 保存才入账；「丢弃」点两下。草稿来自 /api/state 的 settings，窗口回到前台时随状态刷新。
// 行消失（入账 / 丢弃 / 别处处理）先收起 320ms 再移除；整张卡在有草稿时展开、清空时收起。
import {useEffect, useState} from 'react';
import {api} from '../core/api';
import {draftPrice, draftsOf, type PurchaseDraft} from '../core/purchase-drafts';
import {Collapse} from '../components/ui/Collapse';
import {openRecordForm} from '../forms/RecordForm';
import {useApp} from '../state/AppContext';
import './PurchaseDrafts.css';

type Shown = {d: PurchaseDraft; open: boolean};

function useLingering(drafts: PurchaseDraft[], ms = 320): Shown[] {
  const [shown, setShown] = useState<Shown[]>(() => drafts.map(d => ({d, open: true})));
  const ids = drafts.map(d => d.id).join();
  useEffect(() => {
    const live = new Set(drafts.map(d => d.id));
    setShown(prev => {
      const kept = prev.map(s => live.has(s.d.id) ? {d: drafts.find(d => d.id === s.d.id)!, open: s.open} : {...s, open: false});
      const added = drafts.filter(d => !prev.some(s => s.d.id === d.id)).map(d => ({d, open: false}));
      return [...kept, ...added];
    });
    const show = window.requestAnimationFrame(() => setShown(prev => prev.map(s => live.has(s.d.id) ? {...s, open: true} : s)));
    const drop = window.setTimeout(() => setShown(prev => prev.filter(s => live.has(s.d.id))), ms);
    return () => { window.cancelAnimationFrame(show); window.clearTimeout(drop); };
  }, [ids]);   // eslint-disable-line react-hooks/exhaustive-deps
  return shown;
}

export function PurchaseDrafts() {
  const app = useApp();
  const drafts = draftsOf(app.state.settings);
  const shown = useLingering(app.modules.acquisition ? drafts : []);
  const [arming, setArming] = useState('');
  const [busy, setBusy] = useState('');
  const discard = async (d: PurchaseDraft) => {
    if (arming !== d.id) { setArming(d.id); return; }
    setBusy(d.id);
    try { await api('purchase-drafts/discard', {id: d.id}); await app.refresh(); app.toast('已丢弃草稿'); }
    catch (e) { app.toast(e instanceof Error ? e.message : String(e), 'warn'); }
    finally { setBusy(''); setArming(''); }
  };
  const count = shown.filter(s => s.open).length;
  return <Collapse open={count > 0}>
    <section className="purchase-drafts" aria-label="待确认买入">
      <h2>待确认买入 <b>{drafts.length}</b><small>Agent 记下的，核对后保存才入账</small></h2>
      <ul>{shown.map(({d, open}) => <li key={d.id}><Collapse open={open}>
        <div className="pd-row">
          <div className="pd-text">
            <strong>{d.title}</strong><span>{d.artist}</span>
            <small>{[d.wantedFor ? `为${d.wantedFor}找的` : '', draftPrice(d), d.location,
              d.condition, d.via].filter(Boolean).join(' · ')}</small>
            {d.note ? <small className="pd-note">{d.note}</small> : null}
          </div>
          <div className="pd-actions">
            {d.url ? <a className="link-button" href={d.url} target="_blank" rel="noopener noreferrer">商品页</a> : null}
            <button type="button" className={arming === d.id ? 'danger' : 'quiet'} disabled={busy === d.id}
              onBlur={() => setArming(a => a === d.id ? '' : a)} onClick={() => void discard(d)}>
              {arming === d.id ? '确认丢弃' : '丢弃'}</button>
            <button type="button" className="primary" onClick={() => openRecordForm(app, undefined, undefined, undefined, d)}>核对入账</button>
          </div>
        </div>
      </Collapse></li>)}</ul>
    </section>
  </Collapse>;
}
