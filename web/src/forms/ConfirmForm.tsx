// 确认表单族：签收 / 回滚 / 撤销运输 / 确认收货 / 撤销售出 / 退款退货 / 寄回运费 / 撤销退款 / 恢复备份。
// 退货时可另填自己承担的寄回运费（2026-11-21，两趟运费常不一样），已退货后也能补填。
// 提交时路由到对应 API。日期一律用「今天/昨天/选日期」快捷行；确认收货先给
// 金额摘要（到手 / 利润 / 成交价口径），不可逆后果独立成警示行。
import {useState} from 'react';
import {Seg} from '../components/ui/Seg';
import {api, apiUpload} from '../core/api';
import {dayText, momentText, shipFeeText, sum, today, yuan} from '../core/format';
import {useApp} from '../state/AppContext';
import type {BackupFile, Sale} from '../types';
import {MoneyRow, DateChipsRow} from './fields';
import {FormMessage, useFormFeedback} from './form-feedback';
import {useFormSubmit} from './shared';
import {RollbackBlocked, rollbackStuck} from './RollbackBlockers';

export type ConfirmKind = 'arrive' | 'undo_arrive' | 'cancel_shipment' | 'receive' | 'cancel' | 'refund' | 'return_postage' | 'undo_refund' | 'restore';

export const CONFIRM_TITLES: Record<ConfirmKind, string> = {
  arrive: '确认签收',
  undo_arrive: '回滚签收',
  cancel_shipment: '撤销运输',
  receive: '确认收货',
  cancel: '撤销售出',
  refund: '退款 / 退货',
  return_postage: '寄回运费',
  undo_refund: '撤销退款',
  restore: '恢复完整备份',
};

// 确认收货摘要卡：与售出卡片同口径（日元单显示原币 + 折算）；
// 成本未知的明细利润不计入合计，显示「利润待补」。
function ReceiveSummary({sale: s}: {sale: Sale}) {
  const app = useApp();
  const unknown = s.items.some(i => i.profit === null);
  const net = sum(s.items, 'net');
  const profit = sum(s.items, 'profit');
  return (
    <div className="preview sale-preview receive-summary">
      <div className="line">
        <b>{yuan(net)}</b><span>到手</span>
        {app.modules.acquisition && !unknown ? <>
          <span className="hint">· 利润</span>
          <span className={Number(profit) < 0 ? 'negative' : 'positive'}>{yuan(profit)}</span>
        </> : null}
        {app.modules.acquisition && unknown ? <span className="hint">· 利润待补</span> : null}
        {s.items.length > 1 ? <span className="hint">· {s.items.length} 张合计</span> : null}
      </div>
      <p>{[`成交价 ${shipFeeText(s.currency, s.grossOriginal, s.gross)}`,
        Number(s.fees || 0) ? `平台扣费 ${shipFeeText(s.currency, s.feesOriginal, s.fees)}` : '',
        Number(s.postage || 0) ? `寄出运费 ${shipFeeText(s.currency, s.postageOriginal, s.postage || '0')}` : '',
        Number(s.packing || 0) ? `打包费 ${shipFeeText(s.currency, s.packingOriginal, s.packing || '0')}` : ''].filter(Boolean).join(' − ')}</p>
      <p>{[s.channel, `${dayText(s.date)}售出`].filter(Boolean).join(' · ')}</p>
    </div>
  );
}

function ReturnPostageRow({date, value, onValue}: {date: string; value: string; onValue: (v: string) => void}) {
  return <MoneyRow label="寄回运费" exchange="CNY" day={date} id="f-return-postage" name="returnPostage"
    min="0" step="0.01" inputMode="decimal" placeholder="买家承担就留空" value={value} onValue={onValue}/>;
}

export function ConfirmForm({kind, id, arriveCount, sale, restoreData, restoreFile}: {
  kind: ConfirmKind;
  id?: string;
  arriveCount?: number;
  sale?: Sale;
  restoreData?: BackupFile;
  /** 完整备份包（zip）：整包上传恢复；没有时按旧版 .json 备份（restoreData）恢复 */
  restoreFile?: File;
}) {
  const app = useApp();
  const {error, saving, run} = useFormSubmit();
  const feedback = useFormFeedback();
  const [date, setDate] = useState(today());
  const [refund, setRefund] = useState(sale ? sale.gross : '');   // 收货后仅退款多半只退一部分，选了再清空
  const [returnPostage, setReturnPostage] = useState(sale?.returnPostage ?? '');
  // 退款场景：还没发货（unshipped）/ 已发货买家退回（returned）/ 收货后只退款、专辑留给买家（kept）。默认不选，避免点错
  const [mode, setMode] = useState<'' | 'unshipped' | 'returned' | 'kept'>('');
  const received = sale?.status === 'complete';
  const [ack, setAck] = useState(false);
  // 回滚签收预检：有卡住的专辑就换成「还不能回滚签收」，只留「知道了」（服务端仍兜底）
  const stuck = kind === 'undo_arrive' ? rollbackStuck(app, id) : [];
  const blocked = stuck.length > 0;

  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    run(app, async () => {
      if (kind === 'restore') return restoreFile ? apiUpload('restore-archive', restoreFile) : api('restore', restoreData);
      if (kind === 'arrive') return api('shipment-action', {id, action: 'arrive', date});
      if (kind === 'undo_arrive') return api('shipment-action', {id, action: 'undo_arrive'});
      if (kind === 'cancel_shipment') return api('shipment-action', {id, action: 'cancel'});
      if (kind === 'refund') {
        if (!mode) throw new Error('请先选择退款场景');
        const returned = mode === 'returned';
        return api('sale-action', {id, action: kind, refund, date, unshipped: mode === 'unshipped', returned, ...(returned ? {returnPostage} : {})});
      }
      if (kind === 'return_postage') return api('sale-action', {id, action: kind, returnPostage});
      return api('sale-action', {id, action: kind, date});
    });
  };

  return (
    <form id="simple-form" onSubmit={submit} noValidate onSubmitCapture={feedback.onSubmitCapture}>
      <div className="drawer-body">
        {feedback.feedback}
        {kind === 'arrive' && (
          <>
            <p>整包 {arriveCount ?? ''} 张专辑转入国内库存。</p>
            <div className="row-group">
              <DateChipsRow label="签收日期" value={date} onChange={setDate}/>
            </div>
            <p className="small-note">误操作可在「最近签收」里回滚。</p>
          </>
        )}
        {kind === 'undo_arrive' && (blocked ? <RollbackBlocked shipmentId={id} stuck={stuck}/> : <p>这批专辑将退回「海外在途」，签收日期清空。</p>)}
        {kind === 'cancel_shipment' && <p>包裹取消，专辑退回「海外库存」，运费分摊从成本中扣回。</p>}
        {kind === 'receive' && (
          <>
            {sale && <ReceiveSummary sale={sale}/>}
            <div className="row-group">
              <DateChipsRow label="到账日期" value={date} onChange={setDate}/>
            </div>
            <p className="confirm-note">交易将转为「已售出」，{app.modules.acquisition ? '利润' : '到账金额'}计入统计；平台扣费与寄出运费仍可修改。</p>
          </>
        )}
        {kind === 'cancel' && <p>用于纠正误记或未成交，专辑回到原状态，交易保留撤销历史。</p>}
        {kind === 'undo_refund' && <p>用于纠正点错的退款 / 退货：交易回到「{sale?.receivedDate ? '已售出' : '售出中'}」，退款金额清空{sale?.status === 'returned' || sale?.unshipped
          ? '，退回库存的专辑重新挂回这笔交易（专辑已再次售出或移动时不能撤销）' : ''}{sale?.unshipped ? '，清零的平台扣费与寄出运费恢复' : ''}{sale?.returnPostage ? '，寄回运费清空' : ''}。之后可重新选退款或退货。</p>}
        {kind === 'refund' && (
          <>
            <Seg className="refund-mode" ariaLabel="退款场景" value={mode} onValue={v => { setMode(v as typeof mode); if (received) setRefund(v === 'kept' ? '' : sale.gross); }}
                 options={received ? [{value: 'returned', label: '退货 · 专辑寄回'}, {value: 'kept', label: '仅退款 · 买家留着'}]
                   : [{value: 'unshipped', label: '还没发货 · 退款'}, {value: 'returned', label: '已发货 · 退货'}]}/>
            <p className="help">{mode === 'unshipped'
              ? '专辑没离手，回到售出前的库存；平台扣费与寄出运费清零，不计损失。'
              : mode === 'returned'
                ? <>买家收到后退回，专辑回到{app.modules.circulation ? '国内库存' : '我的收藏'}；平台扣费、寄出运费与自己承担的寄回运费记为损失。</>
                : mode === 'kept' ? '专辑仍算已售出，退掉的钱从到手和利润里扣。'
                  : received ? '先选场景：专辑寄回来，还是只退一部分钱。' : '先选场景：还没发货就退款，还是买家收到后退货。'}{received && mode
                ? <> {sale.receivedDate ? `${dayText(sale.receivedDate)}到账时` : '到账时'}已经算进去的{app.modules.acquisition ? '利润' : '到手'}，在处理日期那个月减掉。</> : null}</p>
            <div className="row-group">
              <MoneyRow label="退款总额" exchange="CNY" day={date} id="f-refund" name="refund" required min="0"
                max={sale?.gross} step="0.01" inputMode="decimal" placeholder="0.00" value={refund} onValue={setRefund}/>
              {mode === 'returned' ? <ReturnPostageRow date={date} value={returnPostage} onValue={setReturnPostage}/> : null}
              <DateChipsRow label="处理日期" value={date} onChange={setDate}/>
            </div>
          </>
        )}
        {kind === 'return_postage' && (
          <>
            <p className="help">买家退回专辑时由你承担的运费，与寄出运费分开记，计入这笔交易的损失；买家承担就留空。</p>
            <div className="row-group"><ReturnPostageRow date={date} value={returnPostage} onValue={setReturnPostage}/></div>
          </>
        )}
        {kind === 'restore' && (
          <>
            <p>将替换当前数据：备份中有 <strong>{restoreData?.records.length}</strong> 张专辑、
              <strong>{restoreData?.shipments?.length ?? 0}</strong> 个包裹和
              <strong>{restoreData?.sales.length}</strong> 笔交易。</p>
            <p className="small-note">备份日期：{momentText(restoreData?.createdAt)}。{restoreFile
              ? `照片、封面等文件一并替换（${(restoreFile.size / 1048576).toFixed(1)} MB）。`
              : '这是旧版备份，只有账本、不含照片：现有照片保留不动。'}恢复前会自动保存当前数据。</p>
            <label className="check-line">
              <input type="checkbox" required checked={ack} onChange={e => setAck(e.target.checked)}/>
              我确认用此备份替换当前数据
            </label>
          </>
        )}
      </div>
      {blocked ? <div className="drawer-footer">
        <button type="button" className="rollback-ack" onClick={() => app.backDrawer()}>知道了</button>
      </div> : <div className="drawer-footer">
        <FormMessage error={error}/>
        <button type="button" onClick={() => app.backDrawer()}>取消</button>
        <button type="submit" className="primary" aria-busy={saving} disabled={saving || (kind === 'refund' && !mode)}>
          {kind === 'receive' ? '确认收货' : kind === 'refund' ? (mode === 'returned' ? '确认退货' : '确认退款') : kind === 'return_postage' ? '保存' : '确认'}
        </button>
      </div>}
    </form>
  );
}
