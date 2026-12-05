// 售出单抽屉（2026-12-05）：从「回滚签收」的卡住列表点售出中的专辑进来，
// 复用售出中页的销售单卡片（修改费用 / 确认收货 / ⋯ 退款退货、撤销售出），处理完不用离开当前页面。
import type {AppCtx} from '../state/AppContext';
import {useApp} from '../state/AppContext';
import type {Sale} from '../types';
import {openDetail} from '../forms/DetailDrawer';
import {openArtistDrawer} from '../forms/ArtistDrawer';
import {openSaleCostsForm} from '../forms/SaleCostsForm';
import {SaleCard} from './SaleCard';

/** 这张专辑当前挂着的售出中交易 */
export function shippingSaleOf(app: AppCtx, recordId: string): Sale | undefined {
  return app.state.sales.find(s => s.status === 'shipping' && s.items.some(i => i.recordId === recordId));
}

export function openSaleDrawer(app: AppCtx, id: string, back: {label: string; run: () => void}) {
  app.openDrawer({title: '售出单', content: <SaleBody id={id}/>, back});
}

function SaleBody({id}: {id: string}) {
  const app = useApp();
  const s = app.state.sales.find(x => x.id === id);
  if (!s) return <p className="small-note">这笔交易已不存在。</p>;
  const back = {label: '返回售出单', run: () => { app.backDrawer(); }};
  return <div className="sale-sheet">
    <SaleCard s={s} onDetail={rid => openDetail(app, rid, back)} onArtist={name => openArtistDrawer(app, name, {back})} onEditCosts={() => openSaleCostsForm(app, s)}/>
  </div>;
}
