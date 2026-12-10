// 打印一个运输批次的标签（2026-12-10 用户）：列出这批每张的编号和专辑，生成 A4 不干胶 PDF（core/label-sheet），手机上走系统分享面板去打印或存下。
// 与导出清单同一套：iOS 只许在点按后很短时间内打开分享面板，过期（NotAllowedError）就留着文件，按钮换成「分享 PDF」再点一下。
import {useState} from 'react';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import {saveFile} from '../core/download';
import {LABELS_PER_PAGE, renderLabelSheet, type LabelItem} from '../core/label-sheet';
import {FormMessage} from './form-feedback';
import './LabelSheetForm.css';

export function openLabelSheet(app: AppCtx, shipmentId: string) {
  app.openDrawer({title: '打印标签', asForm: true, compact: true, content: <LabelSheetForm id={shipmentId}/>});
}

function LabelSheetForm({id}: {id: string}) {
  const app = useApp();
  const s = app.state.shipments.find(x => x.id === id);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [ready, setReady] = useState<File | null>(null);
  const items: LabelItem[] = (s?.items ?? []).flatMap(i => {
    const r = app.rec(i.recordId);
    return r?.label ? [{code: r.label, artist: r.artist, title: r.title}] : [];
  }).sort((a, b) => a.code.localeCompare(b.code, 'en', {numeric: true}));
  const pages = Math.ceil(items.length / LABELS_PER_PAGE);

  const share = async (file: File) => {
    try { await saveFile(file); }
    catch (e) {
      if (e instanceof DOMException && e.name === 'NotAllowedError') { setReady(file); app.toast('PDF 已生成，点「分享 PDF」打印或保存', 'warn'); return; }
      throw e;
    }
    app.closeDrawer(true);
  };
  const run = async () => {
    setError('');
    setBusy(true);
    try {
      await share(ready ?? new File([await renderLabelSheet(items)], `标签-${s?.batch}.pdf`, {type: 'application/pdf'}));
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  };

  return <form className="label-sheet-form" onSubmit={e => { e.preventDefault(); void run(); }}>
    <div className="drawer-body">
      <p className="label-sheet-note">A4 不干胶 3 × 8 格（70 × 37 毫米）· {items.length} 张{pages > 1 ? `，${pages} 页` : ''}。打印时选「实际大小」，不要缩放。</p>
      <ol className="label-sheet-list" aria-label="标签">
        {items.map(it => <li key={it.code}><b>{it.code}</b><span>{it.artist} — {it.title}</span></li>)}
      </ol>
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      <button type="button" onClick={() => app.backDrawer()}>取消</button>
      <button type="submit" className="primary" aria-busy={busy} disabled={busy || !items.length}>{busy ? '正在生成…' : ready ? '分享 PDF' : '生成 PDF'}</button>
    </div>
  </form>;
}
