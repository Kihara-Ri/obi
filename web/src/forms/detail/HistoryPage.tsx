// 流转记录（详情的二级页）与它在专辑详情里的入口行。步骤由 core/copy-history 从单据推出，这里不能修改；
// 点运输步骤打开那一批包裹，点售出步骤打开那笔交易，日期和金额在那里改，这里跟着变。
import {useState} from 'react';
import {FlowIco} from '../../components/icons';
import {HistoryTimeline} from '../../components/HistoryTimeline';
import {NavRow} from '../../components/ui/NavRow';
import {copyHistory, currentStep} from '../../core/copy-history';
import type {HistoryStep} from '../../core/copy-history';
import {dayText} from '../../core/format';
import {useApp} from '../../state/AppContext';
import type {AppCtx} from '../../state/AppContext';
import type {AlbumRecord} from '../../types';
import {openSaleDrawer} from '../../pages/SaleDrawer';
import {openShipmentDrawer} from '../../pages/ShipmentDrawer';

const historyOf = (app: AppCtx, r: AlbumRecord) => copyHistory(r, app.state.sales, app.state.shipments, app.modules);

export function openHistoryPage(app: AppCtx, id: string) {
  app.openDrawer({title: '流转记录', content: <HistoryBody id={id}/>,
    back: {label: '返回专辑详情', run: () => { app.backDrawer(); }}});
}

function HistoryBody({id}: {id: string}) {
  const app = useApp();
  const [showUndone, setShowUndone] = useState(false);
  const r = app.rec(id);
  if (!r) return null;
  const groups = historyOf(app, r);
  const undone = groups.reduce((n, g) => n + g.steps.filter(s => s.undone).length, 0);
  const back = {label: '返回流转记录', run: () => { app.backDrawer(); }};
  const open = (s: HistoryStep) => s.shipmentId ? openShipmentDrawer(app, s.shipmentId, back.label, id) : openSaleDrawer(app, s.saleId!, back);
  return <div className="detail-page">
    <HistoryTimeline groups={groups} purchase={app.modules.acquisition ? r : undefined} showUndone={showUndone} onOpen={open}/>
    {undone ? <button type="button" className="history-undone" aria-expanded={showUndone} onClick={() => setShowUndone(v => !v)}>
      {showUndone ? '收起已撤销的记录' : `已撤销的记录 ${undone} 条`}</button> : null}
  </div>;
}

/** 详情页入口行：右侧是现在停在哪一步。只整理收藏、没有交易和海外周转时没有流转可看，不显示 */
export function HistoryEntry({r}: {r: AlbumRecord}) {
  const app = useApp();
  if (!app.modules.trading && !app.modules.circulation) return null;
  const now = currentStep(historyOf(app, r));
  const value = [dayText(now?.date), now?.brief].filter(Boolean).join(' ');
  return <NavRow icon={FlowIco} title="流转记录" value={<span key={value} className="history-entry-value">{value}</span>}
    ariaLabel={`流转记录：${value}`} onClick={() => openHistoryPage(app, r.id)}/>;
}
