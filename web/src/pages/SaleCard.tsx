// 售出中与已交易共用销售单卡片：专辑、金额与操作集中展示。
// 2026-11-17 收紧：售出中用「已 N 天」徽标代替状态标签（久等变提醒色）；费用明细收成一行；
// 已退货可补填寄回运费（2026-11-21），费用行补上退款与寄回运费，算式能对上利润。
// 2026-12-03：合单逐件定价，打包费（有才显示）与扣费、运费一样整单共享。
// 2026-12-05：扣费、运费为 0 也不显示（私人渠道没有平台扣费）。
// 售出中只露「修改费用」「确认收货」（2026-11-19：修改费用最常用，换到外面），「退款 / 退货」「撤销售出」收进「⋯」；单张不写「1 张」。
// 2026-12-25：「定金与发货」从「⋯」移到金额旁边，收在里面时用户找不到。
import type {ReactNode} from 'react';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import type {AlbumRecord, Sale} from '../types';
import {SALE_NAMES} from '../types';
import {dayText, shipFeeText, sum, yuan} from '../core/format';
import {AlbumSummary} from '../components/AlbumSummary';
import {ShipmentStack} from '../components/ShipmentStack/ShipmentStack';
import {ShopMark} from '../components/ShopField';
import {MoreIco, RefundIco, UndoIco} from '../components/icons';
import {useAmountTransition} from '../hooks/useAmountTransition';
import {openDetail} from '../forms/DetailDrawer';
import {CONFIRM_TITLES, ConfirmForm} from '../forms/ConfirmForm';
import {rollbackTitle} from '../forms/RollbackBlockers';
import {destOfStatus} from './cardFly';
import {depositOf, owedOf, saleBadge, stageOf} from '../core/sale-progress';
import {openBalanceForm, openSaleTermsForm, openShipForm} from '../forms/SaleProgressForm';

function openConfirm(app: AppCtx, kind: keyof typeof CONFIRM_TITLES,
                    opts: {id?: string; sale?: Sale; arriveCount?: number} = {}) {
  const title = (kind === 'undo_arrive' && rollbackTitle(app, opts.id)) || CONFIRM_TITLES[kind];
  app.openDrawer({title, asForm: true, compact: true,
    content: <ConfirmForm kind={kind} id={opts.id} sale={opts.sale} arriveCount={opts.arriveCount}/>});
}

// 「⋯」更多操作：贴底操作单，标题写明是哪一笔；每项「图标 + 名称 + 一句说明」，
// 选一项后在抽屉栈里推入对应表单（取消回到这里）
function openSaleMore(app: AppCtx, s: Sale) {
  const first = app.rec(s.items[0]?.recordId ?? '')?.title || '这笔交易';
  const row = (ico: ReactNode, label: string, hint: string, run: () => void, cls = '') => (
    <button type="button" className={cls} onClick={run}>{ico}<span><b>{label}</b><small>{hint}</small></span></button>);
  app.openDrawer({title: s.items.length > 1 ? `${first} 等 ${s.items.length} 张` : first, compact: true, content: (
    <div className="sale-more">
      {row(RefundIco, '退款 / 退货', '买家退款，或专辑退回到国内库存', () => openConfirm(app, 'refund', {id: s.id, sale: s}))}
      {row(UndoIco, '撤销售出', '记错了或没成交，专辑回到原状态', () => openConfirm(app, 'cancel', {id: s.id}), 'danger')}
    </div>)});
}

// 售出中的合单是一个待寄的包裹：和海外在途一样先收成一摞，金额合计和按钮留在外面。抽屉里打开时直接展开。
function SaleItems({records, open, children}: {records: AlbumRecord[]; open: boolean; children: ReactNode}) {
  return records.length > 1 ? <ShipmentStack records={records} defaultOpen={open}>{children}</ShipmentStack> : <>{children}</>;
}

// 完整销售单；多张合单仍按独立副本展示。
export function SaleCard({s, onArtist, onEditCosts, onDetail}: {s: Sale; onArtist: (artist: string) => void; onEditCosts: () => void;
  /** 抽屉里打开时传入，让专辑详情带上返回 */ onDetail?: (id: string) => void}) {
  const app = useApp();
  const unknown = s.items.some(i => i.profit === null);
  const net = sum(s.items, 'net');
  const profit = sum(s.items, 'profit');
  const shipping = s.status === 'shipping';
  const paid = depositOf(s), owed = owedOf(s), stage = stageOf(s);
  const refunded = s.status === 'refunded' || s.status === 'returned';
  const wait = saleBadge(s);
  const badge = shipping
    ? <span className={'pill wait-days' + (wait.urgent ? ' is-long' : '')}
            title={wait.hint}>{wait.text}</span>
    : <span className={`pill ${s.status === 'complete' ? 'sold' : 'pending-pill'}`}>{s.unshipped ? '未发货退款' : SALE_NAMES[s.status]}</span>;
  const info = [
    `${dayText(s.date)}售出`,
    s.shippedDate && s.shippedDate !== s.date ? `${dayText(s.shippedDate)}${s.shipGroup ? '合并发出' : '发出'}` : '',
    s.buyer ? `给 ${s.buyer.name}` : '',
    !shipping && s.receivedDate ? `${dayText(s.receivedDate)}到账` : '',
    s.orderId ? `单 ${s.orderId}` : '', s.address || '',
  ].filter(Boolean);
  // 收尾款、发货、改费用后徽标、说明和按钮一起换：卡片高度平滑过渡，后面的卡片随之移动
  const card = useAmountTransition<HTMLElement>([stage, wait.text, ...info, paid, owed, s.fees, s.postage, s.packing].join('|'));
  const count = [s.items.length > 1 ? `${s.items.length} 张` : '', s.note || ''].filter(Boolean).join(' · ');
  return (
    <article className="sale-card" data-id={s.id} ref={card}>
      <div className="sale-top">
        {badge}
        <span className="when info">
          {/* 售出平台用品牌图标（与买入渠道同一套 ShopMark），读屏与长按悬停仍给出平台名 */}
          {s.channel ? <span className="shop-mark-inline" role="img" aria-label={`平台 ${s.channel}`} title={s.channel}><ShopMark name={s.channel}/></span> : null}
          {/* 每项整体不断开（单号不会被拆成两行），只在「 · 」处折行 */}
          {info.map((x, k) => <span key={k}>{k ? ' · ' : ''}<span className="nowrap">{x}</span></span>)}
        </span>
        <span className="spacer"/>
        {count ? <span className="when count">{count}</span> : null}
      </div>
      <SaleItems records={shipping && s.items.length > 1 ? s.items.flatMap(i => app.rec(i.recordId) ?? []) : []} open={!!onDetail}>
      <div className="sale-items">
        {s.items.map(i => {
          const r = app.rec(i.recordId);
          if (!r) return null;
          return (
            <AlbumSummary key={i.recordId} r={r} onDetail={() => onDetail ? onDetail(r.id) : openDetail(app, r.id)} onArtist={onArtist} packagingIconOnly={shipping} money={<>
              {app.modules.acquisition ? <small>{r.cost === null ? '成本待补' : `成本 ${yuan(r.cost)}`}</small> : null}
              <div className="album-money-main">
                <small>{shipping ? '预计到手' : '到手'}</small>
                <b>{yuan(i.net)}</b>
                {app.modules.acquisition ? i.profit !== null
                  ? <small className={Number(i.profit) < 0 ? 'negative' : 'positive'}>
                    {shipping ? '预估利润' : '利润'} {yuan(i.profit)}
                  </small>
                  : <small>利润待补</small> : null}
              </div>
            </>}/>
          );
        })}
      </div>
      </SaleItems>
      <div className="sale-foot">
        {/* 费用明细一行：到手价与利润已在右侧，这里只交代怎么算出来 */}
        <p className="sale-fees">
          {/* 每项整体不断开，项与项之间的空格留在外面作折行点（日元带折算时一行放不下） */}
          <span>成交 {shipFeeText(s.currency, s.grossOriginal, s.gross)}</span>
          {Number(s.fees || 0) ? <>{' '}<span>− 扣费 {shipFeeText(s.currency, s.feesOriginal, s.fees)}</span></> : null}
          {Number(s.postage || 0) ? <>{' '}<span>− 运费 {shipFeeText(s.currency, s.postageOriginal, s.postage || '0')}</span></> : null}
          {Number(s.packing || 0) ? <>{' '}<span>− 打包 {shipFeeText(s.currency, s.packingOriginal, s.packing || '0')}</span></> : null}
          {refunded ? <>{' '}<span>− 退款 {yuan(sum(s.items, 'refund'))}</span></> : null}
          {s.returnPostage ? <>{' '}<span>− 寄回运费 {yuan(s.returnPostage)}</span></> : null}
          {/* 委托交付：成交价里已经先收了定金，售出中写还需收多少（成交价 − 定金） */}
          {paid ? <span className="sale-deposit">已收定金 {yuan(paid)}{shipping
            ? owed ? `，还需收 ${yuan(owed)}` : s.balancePaid ? '，尾款已收' : '' : ''}</span> : null}
        </p>
        {/* 写在金额旁边：收进「⋯」时，想记定金或等着一起寄的人找不到 */}
        {shipping ? <button type="button" className="sale-terms" title="已收定金、尾款日、发货状态和归属客户"
          onClick={() => openSaleTermsForm(app, s)}>定金与发货<i aria-hidden="true">›</i></button> : null}
        {s.items.length > 1 ? <div className="cell total"><span>{shipping ? '预计到手合计' : '到手合计'}</span><b>{yuan(net)}</b></div> : null}
        {s.items.length > 1 && app.modules.acquisition ? <div className="cell total">
          <span>{shipping ? '预估利润' : '利润'}</span>
          <b className={unknown ? '' : Number(profit) < 0 ? 'negative' : 'positive'}>
            {unknown ? '待补' : yuan(profit)}
          </b>
        </div> : null}
        <span className="spacer"/>
        {shipping && (
          <div className="actions">
            <button className="sale-more-btn" aria-label="更多操作" title="更多操作"
                    onClick={() => openSaleMore(app, s)}>{MoreIco}</button>
            <button onClick={onEditCosts}>修改费用</button>
            {/* 主按钮跟着进度走：等尾款 → 待发货 → 已发出 */}
            {stage === 'balance' ? <button className="primary" onClick={() => openBalanceForm(app, s)}>收到尾款</button>
              : stage === 'ship' ? <button className="primary" onClick={() => openShipForm(app, s)}>发货</button>
                : <button className="primary" onClick={() => openConfirm(app, 'receive', {id: s.id, sale: s})}>确认收货</button>}
          </div>
        )}
        {s.status === 'complete' && (
          <div className="actions">
            <button className="quiet" onClick={() => openConfirm(app, 'refund', {id: s.id, sale: s})}>退款 / 退货</button>
            <button onClick={onEditCosts}>修改费用</button>
          </div>
        )}
        {refunded && (
          <div className="actions">
            <button className="quiet" onClick={() => openConfirm(app, 'undo_refund', {id: s.id, sale: s})}>撤销退款</button>
            {s.status === 'returned' ? <button onClick={() => openConfirm(app, 'return_postage', {id: s.id, sale: s})}>
              {s.returnPostage ? '修改寄回运费' : '填寄回运费'}</button> : null}
          </div>
        )}
      </div>
    </article>
  );
}

/** 销售单的去处：跟着第一张专辑走（收货 → 交易记录，撤销 / 退货 → 库存，撤销退款 → 售出中或留在交易记录） */
export const saleDest = (app: AppCtx) => (id: string) => {
  const s = app.state.sales.find(x => x.id === id);
  return destOfStatus(app.rec(s?.items[0]?.recordId ?? '')?.status);
};

export {openConfirm};
