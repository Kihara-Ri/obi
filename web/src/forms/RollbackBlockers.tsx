// 回滚签收的预检（2026-12-05，方案 A 精简列表）：打开弹窗时就用 state 里的记录查这批专辑，
// 有不在国内库存的，弹窗换成「还不能回滚签收」：一行灰字说明张数，卡住的专辑每张一行
// （小封面 + 专辑名 / 艺人 + 状态标签 + 箭头，最多 5 行，再多写「等 N 张」），下面按状态提示怎么解决，
// 底部只有「知道了」。每行可点：售出中的打开对应售出单，其余打开专辑详情，都带「返回回滚签收」。
// 服务端 undo_arrive 的检查与点名报错保留，作为兜底。
import type {AppCtx} from '../state/AppContext';
import {useApp} from '../state/AppContext';
import type {AlbumRecord, Status} from '../types';
import {statusName} from '../core/modules';
import {NavRow} from '../components/ui/NavRow';
import {Cover} from '../components/Cover';
import {openDetail} from './DetailDrawer';
import {openSaleDrawer, shippingSaleOf} from '../pages/SaleDrawer';

/** 卡住超过这么多张时只列前几张，其余写「等 N 张」 */
const MAX_ROWS = 5;

/** 每种状态怎么解决；按这个顺序出现 */
const FIX: [Status, string][] = [
  ['shipping', '售出中：先给这笔售出登记退货，再回来回滚。'],
  ['sold', '已售出：已确认收货，不能再退货，这批只能保持签收。'],
  ['trash', '回收站：先在设置的回收站里恢复，再回来回滚。'],
  ['overseas', '海外库存：先在专辑详情「管理」里把位置改回国内库存，再回来回滚。'],
  ['transit', '海外在途：已装进另一批运输，先撤销那一批，再回来回滚。'],
];

/** 这批里已不在国内库存、挡住回滚的专辑（找不到包裹或不是已签收时为空，交给服务端） */
export function rollbackStuck(app: AppCtx, shipmentId?: string): AlbumRecord[] {
  const s = app.state.shipments.find(x => x.id === shipmentId);
  if (!s || s.status !== 'arrived') return [];
  return s.items.map(i => app.rec(i.recordId)).filter((r): r is AlbumRecord => !!r && r.status !== 'domestic');
}

/** 弹窗标题：打开时就定好 */
export function rollbackTitle(app: AppCtx, shipmentId?: string): string | undefined {
  return rollbackStuck(app, shipmentId).length ? '还不能回滚签收' : undefined;
}

function StuckRow({r, index}: {r: AlbumRecord; index: number}) {
  const app = useApp();
  const back = {label: '返回回滚签收', run: () => { app.backDrawer(); }};
  const sale = r.status === 'shipping' ? shippingSaleOf(app, r.id) : undefined;
  const status = statusName(r.status, app.modules);
  const title = r.title || '未命名';
  return <div className="rollback-stuck-row" style={{'--i': index} as React.CSSProperties}>
    <NavRow icon={<span className="rollback-stuck-cover"><Cover r={r}/></span>}
      title={<span className="rollback-stuck-title">{title}<small>{r.artist}</small></span>}
      value={<span className={`pill ${r.status}`}>{status}</span>}
      ariaLabel={`${title}，${status}，${sale ? '查看售出单' : '查看专辑详情'}`}
      onClick={() => sale ? openSaleDrawer(app, sale.id, back) : openDetail(app, r.id, back)}/>
  </div>;
}

export function RollbackBlocked({shipmentId, stuck}: {shipmentId?: string; stuck: AlbumRecord[]}) {
  const app = useApp();
  const total = app.state.shipments.find(x => x.id === shipmentId)?.items.length ?? stuck.length;
  const shown = stuck.slice(0, MAX_ROWS);
  const statuses = new Set(stuck.map(r => r.status));
  const fixes = FIX.filter(([s]) => statuses.has(s));
  return <div className="rollback-stuck">
    <p className="rollback-stuck-count">这批 {total} 张里有 {stuck.length} 张不在国内库存</p>
    <div className="rollback-stuck-list" role="group" aria-label="挡住回滚的专辑">
      {shown.map((r, k) => <StuckRow key={r.id} r={r} index={k}/>)}
      {stuck.length > MAX_ROWS
        ? <p className="rollback-stuck-more" style={{'--i': MAX_ROWS} as React.CSSProperties}>等 {stuck.length} 张</p> : null}
    </div>
    {fixes.map(([s, text]) => <p key={s} className="rollback-stuck-fix">{text}</p>)}
  </div>;
}
