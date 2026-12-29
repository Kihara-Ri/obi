// 管理页（详情的二级页）：买入信息、备注、上架状态与链接、运输、交易历史及流转。
// 每组一张图标卡片，编辑入口在卡片右上角。按用户的操作顺序排，不按字段排；流转操作放最底并保留原有的移除确认语义（回收站可恢复）。
import {PenIco, QuoteIco} from '../../components/icons';
import {ModuleIcon} from '../../components/moduleIcons';
import {ShopMark} from '../../components/ShopField';
import {useApp} from '../../state/AppContext';
import type {AppCtx} from '../../state/AppContext';
import {dayText, momentText, shipFeeText, yuan} from '../../core/format';
import {SALE_NAMES} from '../../types';
import {openListingForm} from '../ListingForm';
import {openRecordCorrectionForm} from '../RecordCorrectionForm';
import {DetailSection} from './DetailSection';
import {PurchaseSection} from './PurchaseSection';
import {Rows} from './Rows';
import {FlowSection} from './FlowSection';

function isMobile() {
  const {userAgent, platform, maxTouchPoints} = navigator;
  return /Android|iPhone|iPad|iPod/.test(userAgent) || (platform === 'MacIntel' && maxTouchPoints > 1);
}

function openXianyuItem(itemId: string) {
  // 在点按手势内交给系统。隐藏链接让长按时只有按钮可交互。
  const link = document.createElement('a');
  link.href = `fleamarket://awesome_detail?id=${encodeURIComponent(itemId)}&flutter=true`;
  link.rel = 'noreferrer';
  link.hidden = true;
  document.body.append(link);
  link.click();
  link.remove();
}

export function openManagePage(app: AppCtx, id: string) {
  app.openDrawer({title: '管理', content: <ManageBody id={id}/>,
    // 返回 = 弹栈露出下面那一层详情（它一直挂载着），不是重新打开一个新详情页：不会重新加载
    back: {label: '返回专辑详情', run: () => { app.backDrawer(); }}});
}

function ManageBody({id}: {id: string}) {
  const app = useApp();
  const {modules} = app;
  const r = app.rec(id);
  if (!r) return null;
  const mobileItemId = r.listed && r.listingUrl && isMobile() ? r.xianyuItemId : undefined;
  const sales = app.state.sales.filter(s => s.items.some(i => i.recordId === id));
  const shipment = r.shipmentId ? app.state.shipments.find(s => s.id === r.shipmentId) : undefined;
  const shipItem = shipment?.items.find(i => i.recordId === id);
  const inStock = ['overseas', 'domestic'].includes(r.status);
  const editListing = () => openListingForm(app, [id], {edit: true, back: '返回管理'});
  return <div className="detail-page">
    <div className="manage-id">
      <p>{r.label ? <b title="编号">{r.label}</b> : null}<span>{[r.createdAt ? `${momentText(r.createdAt)} 录入` : '录入时间未记录', r.storage && `存放 ${r.storage}`].filter(Boolean).join(' · ')}</span></p>
      <button type="button" className="detail-section-edit" onClick={() => openRecordCorrectionForm(app, r)}>{PenIco}<span>更正标题和版号</span></button>
    </div>
    {modules.acquisition ? <PurchaseSection r={r}/> : null}
    {r.note || r.noteAlbum ? <DetailSection icon={QuoteIco} title="备注">
      {r.note ? <p className="note-text"><b>这张副本</b>{r.note}</p> : null}
      {r.noteAlbum ? <p className="note-text"><b>这张专辑（所有副本共享）</b>{r.noteAlbum}</p> : null}
    </DetailSection> : null}
    {modules.trading ? <DetailSection icon={<ModuleIcon name="tag" size={18}/>} title="上架"
        edit={r.listed && inStock ? {label: '编辑上架信息', run: editListing} : undefined}>
      {r.listed ? <div className="detail-line">
        <span>{r.listingChannel ? <span className="shop-mark-inline" aria-hidden="true"><ShopMark name={r.listingChannel}/></span> : null}
          {r.listingChannel || '平台未记录'} · 已上架</span>
        {!r.listingUrl ? <span className="hint">链接未记录</span> : mobileItemId ? (
          <button type="button" className="listing-entry" onContextMenu={e => e.preventDefault()}
            onClick={() => openXianyuItem(mobileItemId)}>打开商品页面 ↗</button>
        ) : <a href={r.listingUrl} target="_blank" rel="noopener noreferrer">打开商品页面 ↗</a>}
      </div> : <p className="detail-line hint">未上架</p>}
    </DetailSection> : null}
    {modules.circulation && shipment && shipment.status !== 'cancelled' ? <DetailSection icon={<ModuleIcon name="plane" size={18}/>} title="运输">
      <Rows rows={[
        {label: shipment.method || '包裹', value: `${dayText(shipment.date)}发货 ${shipment.arrivedDate ? `→ ${dayText(shipment.arrivedDate)}签收` : '· 在途'}`},
        {label: '运费分摊', value: shipFeeText(shipment.currency, shipItem?.feeOriginal, shipItem?.fee || 0)},
      ]}/>
    </DetailSection> : null}
    {modules.trading && sales.length ? <DetailSection icon={<ModuleIcon name="list" size={18}/>} title="交易历史">
      {sales.map(s => {
        const item = s.items.find(i => i.recordId === id)!;
        return <Rows key={s.id} rows={[
          {label: `${dayText(s.date)}售出`, value: SALE_NAMES[s.status] + (s.receivedDate ? ` · ${dayText(s.receivedDate)}到账` : '')},
          {label: '到手', value: <>{yuan(item.net)}{modules.acquisition && item.profit !== null
            ? <> <span className="rmb">利润 {yuan(item.profit)}</span></> : null}</>},
          !!s.address && {label: '地址', value: s.address},
        ]}/>;
      })}
    </DetailSection> : null}
    <FlowSection r={r}/>
  </div>;
}
