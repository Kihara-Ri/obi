// 导出清单（PDF，2026-12-08 用户）：库存清单给别人看哪些能立即发货、哪些要等；委托清单给一位客户看找到了什么、各多少钱、
// 还需付多少。对外成本 = 成本 + 人工费（成本 × 比例 + 固定费），售价 = 对外成本 + 利润，都进到整元；三个数一改就记住
// （默认 15%、10 元、50 元）。个别专辑可手动定价（ExportPrices），导出时存到专辑上。可选显示售价、显示对外成本。
// 「页脚说明」（联系方式、价格有效期）写在每页底部，同样记住。
// 抽屉里先就地显示各段张数（委托另显示合计与还需支付），点「导出 PDF」在页面里生成（core/list-canvas），手机上走系统分享面板。
// iOS 只许在点按后很短时间内打开分享面板，清单大、照片多时生成完已经过了（NotAllowedError，2026-12-08 用户导出时报错）：
// 这时留着生成好的文件，按钮换成「分享 PDF」再点一下（新的点按）就能分享；改了任何选项就作废重来。
import {useEffect, useMemo, useState} from 'react';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import {prefs} from '../core/prefs';
import {today} from '../core/format';
import {saveFile} from '../core/download';
import {api} from '../core/api';
import {orderList, pricedRecords, stockList, type ListDoc, type ListOptions} from '../core/price-list';
import {renderListPdf} from '../core/list-canvas';
import {loadListIcons} from './list-icons';
import {reservationsOf, type ReservePerson} from '../core/reservations';
import {Collapse} from '../components/ui/Collapse/Collapse';
import {Switch} from '../components/ui/Switch/Switch';
import {AmountInput, Field} from './fields';
import {asksOf, changedAsks, ExportPrices} from './ExportPrices';
import {FormMessage} from './form-feedback';
import './ExportListForm.css';

/** person 缺省 = 库存清单；给了 = 这位客户的委托清单 */
export function openExportList(app: AppCtx, person?: ReservePerson) {
  app.openDrawer({title: person ? `导出 ${person.name} 的委托` : '导出唱片一览', asForm: true, compact: true,
    content: <ExportListForm personId={person?.id}/>});
}

// 利润与人工费改了就记住（不等导出；取消、关掉抽屉也不丢）
function useRemembered(key: string, d: string) {
  const [v, set] = useState(() => prefs.get(key, d));
  return [v, (next: string) => { set(next); prefs.set(key, next); }] as const;
}

const flag = (k: string, d: boolean) => prefs.get(k, d ? '1' : '0') === '1';

function ExportListForm({personId}: {personId?: string}) {
  const app = useApp();
  const [profit, setProfit] = useRemembered('list-profit', '50');
  const [laborRate, setLaborRate] = useRemembered('list-labor-rate', '15');
  const [laborFee, setLaborFee] = useRemembered('list-labor-fee', '10');
  const [footer, setFooter] = useRemembered('list-footer', '');
  const [showPrice, setShowPrice] = useState(() => flag('list-price', true));
  const [showCost, setShowCost] = useState(() => flag('list-cost', false));
  const [showPhotos, setShowPhotos] = useState(() => flag('list-photos', true));
  const [busy, setBusy] = useState('');
  const [error, setError] = useState('');
  const [ready, setReady] = useState<File | null>(null);
  const doc = reservationsOf(app.state.settings);
  const person = personId ? doc.people.find(p => p.id === personId) : undefined;
  const options: ListOptions = {profit: Number(profit) || 0, laborRate: Number(laborRate) || 0, laborFee: Number(laborFee) || 0,
    showPrice, showCost, date: today(), photos: !personId && showPhotos, footer};
  const priced = useMemo(() => pricedRecords(app.state.records, doc, person), [app.state.records]);
  const [asks, setAsks] = useState(() => asksOf(priced));
  // 清单按草稿里的手动定价画（还没存也能预览合计）
  const drafted = app.state.records.map(r => r.id in asks || r.askPrice ? {...r, askPrice: asks[r.id] ?? ''} : r);
  const byId = new Map(drafted.map(r => [r.id, r]));
  const list: ListDoc = person ? orderList(person, id => byId.get(id), options) : stockList(drafted, doc, options);
  const count = list.sections.reduce((n, s) => n + s.rows.length, 0);
  const toggle = (key: string, on: boolean, set: (v: boolean) => void) => { set(!on); prefs.set(key, on ? '0' : '1'); };

  const content = JSON.stringify([options, asks]);
  useEffect(() => setReady(null), [content]);
  const share = async (file: File) => {
    try { await saveFile(file); }
    catch (e) {   // 点按已过期：留着文件，等再点一下
      if (e instanceof DOMException && e.name === 'NotAllowedError') { setReady(file); app.toast('PDF 已生成，点「分享 PDF」保存或发送', 'warn'); return; }
      throw e;
    }
    app.closeDrawer(true);
    app.toast('已导出清单');
  };
  const exportPdf = async () => {
    setError('');
    if (ready) { try { await share(ready); } catch (e) { setError(e instanceof Error ? e.message : String(e)); } return; }
    setBusy('正在生成…');
    try {
      const changed = changedAsks(priced, asks);
      if (changed.length) { setBusy('正在保存价格…'); await api('records', {items: changed}); await app.refresh(); }
      const blob = await renderListPdf(list, loadListIcons, setBusy);
      const name = `${person ? `${person.name}-委托清单` : '唱片一览'}-${options.date}.pdf`.replace(/[\\/:*?"<>|]/g, ' ');
      await share(new File([blob], name, {type: 'application/pdf'}));
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy('');
    }
  };

  return <form className="export-form" onSubmit={e => { e.preventDefault(); void exportPdf(); }}>
    <div className="drawer-body">
      <ul className="export-sections" aria-label="清单内容">
        {list.sections.map(s => <li key={s.title} className={`is-${s.tone}`}><i aria-hidden="true"/>{s.title}<b>{s.rows.length}</b></li>)}
        {!count ? <li>没有可以列出的专辑</li> : null}
      </ul>
      <div className="row-group">
        <div className="row">
          <span>显示售价</span>
          <div className="row-value"><Switch on={showPrice} label="显示售价" onToggle={() => toggle('list-price', showPrice, setShowPrice)}/></div>
        </div>
        <Collapse open={showPrice} className="export-profit">
          <div className="row">
            <label htmlFor="export-profit">每张利润</label>
            <div className="row-value">
              <AmountInput id="export-profit" name="export-profit" min="0" step="1" inputMode="numeric" integer
                           value={profit} onValue={setProfit} aria-describedby="export-rule"/>
              <span className="unit">元</span>
            </div>
          </div>
        </Collapse>
        <div className="row">
          <span>显示成本</span>
          <div className="row-value"><Switch on={showCost} label="显示成本" onToggle={() => toggle('list-cost', showCost, setShowCost)}/></div>
        </div>
        {personId ? null : <div className="row">
          <span>附实物照片</span>
          <div className="row-value"><Switch on={showPhotos} label="附实物照片" onToggle={() => toggle('list-photos', showPhotos, setShowPhotos)}/></div>
        </div>}
        <Collapse open={showPrice || showCost} className="export-labor">
          <div className="row">
            <label htmlFor="export-labor-rate">人工费</label>
            <div className="row-value export-labor-value">
              <span className="unit">成本 ×</span>
              <AmountInput id="export-labor-rate" min="0" step="1" inputMode="numeric" integer value={laborRate} onValue={setLaborRate}
                           aria-label="人工费占成本的百分比"/>
              <span className="unit">% +</span>
              <AmountInput id="export-labor-fee" min="0" step="1" inputMode="numeric" integer value={laborFee} onValue={setLaborFee}
                           aria-label="每张固定人工费"/>
              <span className="unit">元</span>
            </div>
          </div>
        </Collapse>
      </div>
      <Field label="页脚说明（每页底部）" name="export-footer" value={footer} maxLength={60} autoComplete="off"
             placeholder="如：微信 xxx，价格 12 月内有效" onChange={e => setFooter(e.target.value)}/>
      <Collapse open={showPrice || showCost}>
        <p className="export-rule" id="export-rule">对外成本 = 成本 + 人工费，售价 = 对外成本 + 利润，都进到整元；清单上的「成本」是对外成本。成本待补的，库存清单写「询价」、委托清单写「待定」</p>
      </Collapse>
      <Collapse open={showPrice}>
        <ExportPrices records={priced} asks={asks} options={options}
                      onAsk={(id, v) => setAsks(a => { const next = {...a}; if (v) next[id] = v; else delete next[id]; return next; })}/>
        {list.totals.length ? <dl className="export-totals">
          {list.totals.map(t => <div key={t.label} className={t.strong ? 'is-strong' : undefined}><dt>{t.label}</dt><dd>{t.value}</dd></div>)}
        </dl> : null}
      </Collapse>
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      <button type="button" onClick={() => app.backDrawer()}>取消</button>
      <button type="submit" className="primary" aria-busy={!!busy} disabled={!!busy || !count}>{busy || (ready ? '分享 PDF' : '导出 PDF')}</button>
    </div>
  </form>;
}
