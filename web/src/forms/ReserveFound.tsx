// 预定条目点「找到了」（空心圆圈）：库里已有同名、还没关联预定的副本时，先列出来点选关联（取消关联后再找回、
// 或先入库后才想起有人要；上次取消关联的那张排第一，其次专辑名一致、同一艺人的）；也可以「入库新的一张」走添加专辑。库里没有就直接打开添加专辑，和以前一样。
// （2026-12-08 用户：取消了已找到就加不回去了）
// 行尾圆圈不再走这里：点圆圈直接记为找到（markFound，不弹任何表单，2026-12-08 用户），之后在条目详情里「扫码入库」才走这里关联。
import {useState} from 'react';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import {ME, bareName, reservationsOf, reserveAct, stockMatches, type ReserveItem} from '../core/reservations';
import {AlbumLine} from '../components/AlbumLine';
import {CheckIco, PlusIco} from '../components/icons';
import {FormMessage} from './form-feedback';
import {useFormSubmit} from './shared';
import {openRecordForm} from './RecordForm';
import type {ReserveTarget} from './record/ReserveLink';

const pending = new Set<string>();

/** 记为找到 / 退回待找；撤销按钮存着旧的 app，所以版本号用这一步服务端返回的新版本，免得撤销时版本冲突 */
async function toggle(app: AppCtx, target: ReserveTarget, found: boolean, revision = reservationsOf(app.state.settings).revision) {
  if (pending.has(target.itemId)) return;
  pending.add(target.itemId);
  const {personId, itemId} = target, mine = personId === ME;
  try {
    const doc = await reserveAct(revision, found ? 'found' : 'unlink', found ? {personId, itemId, recordId: null} : {personId, itemId});
    await app.refresh();
    const text = found ? (mine ? '已记为入手' : '已记为找到，之后点开这张扫码入库') : (mine ? '已退回想要' : '已退回待找');
    app.toast(text, 'ok', {label: '撤销', run: () => { void toggle(app, target, !found, doc.revision); }});
  } catch (e) {
    app.toast(e instanceof Error ? e.message : String(e), 'err');
  } finally { pending.delete(itemId); }
}

/** 点空心圆圈：直接记为找到 / 入手，不关联副本；提示里可撤销 */
export const markFound = (app: AppCtx, target: ReserveTarget) => toggle(app, target, true);
/** 再点一次实心圆圈：退回待找（只给还没入库关联的），提示里可撤销 */
export const unmarkFound = (app: AppCtx, target: ReserveTarget) => toggle(app, target, false);

export function openFound(app: AppCtx, target: ReserveTarget, item: ReserveItem) {
  const hits = stockMatches(reservationsOf(app.state.settings), app.state.records, item);
  if (!hits.length) { openRecordForm(app, undefined, undefined, target); return; }
  app.openDrawer({title: target.personId === ME ? '入手了' : '找到了', asForm: true, compact: true,
    // 上次关联过的或专辑名对上的先选中；只是同一艺人的其他专辑不预选，免得误关联
    content: <FoundChooser target={target} ids={hits.map(r => r.id)}
      pre={hits[0].id === item.lastRecordId || bareName(hits[0].title) === bareName(item.title) ? hits[0].id : ''}/>});
}

function FoundChooser({target, ids, pre}: {target: ReserveTarget; ids: string[]; pre: string}) {
  const app = useApp();
  const {error, saving, run} = useFormSubmit();
  const [pick, setPick] = useState(pre);
  const mine = target.personId === ME;
  const submit = () => run(app, () => reserveAct(reservationsOf(app.state.settings).revision, 'found',
    {personId: target.personId, itemId: target.itemId, recordId: pick}), mine ? '已记为入手' : `已记为${target.name}的预定`);
  return <form onSubmit={e => { e.preventDefault(); void submit(); }}>
    <div className="drawer-body">
      <p className="reserve-pick-title">库里已有</p>
      <div className="reserve-picks" role="radiogroup" aria-label="选择库里的这一张">
        {ids.map(id => { const r = app.rec(id); return r ? <button key={id} type="button" role="radio" aria-checked={pick === id}
          className="reserve-pick" onClick={() => setPick(id)}>
          <AlbumLine r={r} showCost={false}/><span className="reserve-pick-mark" aria-hidden="true">{CheckIco}</span>
        </button> : null; })}
      </div>
      <button type="button" className="link-button reserve-add-item" onClick={() => openRecordForm(app, undefined, undefined, target)}>
        {PlusIco}入库新的一张</button>
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      <button type="button" onClick={() => app.backDrawer()}>取消</button>
      <button type="submit" className="primary" aria-busy={saving} disabled={saving || !pick}>{mine ? '记为已入手' : '记为已找到'}</button>
    </div>
  </form>;
}
