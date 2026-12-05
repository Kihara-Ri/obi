// 添加专辑与预定单的衔接：
// · 从预定页「找到了」打开：表单顶部显示要找的那张（专辑名、艺人仍由条码 / 唱片编号确认发行版后带入），
//   保存后直接把新副本记为该条目「已找到」。
// · 普通添加：保存后若专辑名、艺人对上某条待找的预定，弹出「X预定了这张」，可记为已找到或「不是这张」。
// · 自己想要的（personId = ME）：横幅写「你想要的」，保存后记为已入手；匹配时弹「这张在你的想要清单里」。
import {useEffect, useRef, useState} from 'react';
import type {FormCtx} from './context';
import {useApp} from '../../state/AppContext';
import type {AppCtx} from '../../state/AppContext';
import {ME, itemLabel, matchWanted, reservationsOf, reserveAct, type ReserveItem} from '../../core/reservations';
import {AlbumLine} from '../../components/AlbumLine';
import {FormMessage} from '../form-feedback';
import {useFormSubmit} from '../shared';
import '../../pages/ReservationsPage.css';

export interface ReserveTarget {personId: string; itemId: string; name: string; label: string; title: string; artist: string}

/** 手动录入时专辑名、艺人输入框出现且为空：带入预定的专辑名与艺人（只带一次，之后随用户改） */
export function useReservePrefill(ctx: FormCtx, shown: boolean, target?: ReserveTarget) {
  const done = useRef(false);
  useEffect(() => {
    if (!target || !shown || done.current) return;
    done.current = true;
    if (!ctx.live.current.title && !ctx.live.current.artist) ctx.set({title: target.title, artist: target.artist});
  }, [shown]);   // eslint-disable-line react-hooks/exhaustive-deps
}

export function ReserveBanner({target}: {target?: ReserveTarget}) {
  if (!target) return null;
  const mine = target.personId === ME;
  return <div className="preview reserve-banner" role="note">
    <div className="line"><b>{mine ? '你想要的' : `为 ${target.name} 找`}</b><span>{target.label}</span></div>
    <p>{mine ? '按实物查到发行版后保存，这张会在想要清单里记为已入手。'
      : '按实物查到发行版后保存，这张会记为已找到，不会出现在上架里。'}</p>
  </div>;
}

const link = (app: AppCtx, personId: string, itemId: string, recordId: string) =>
  reserveAct(reservationsOf(app.state.settings).revision, 'found', {personId, itemId, recordId});

/** 新副本保存成功后调用（仍在提交流程里，之后统一刷新）；返回需要稍后弹出的匹配提示 */
export async function afterRecordCreated(app: AppCtx, recordId: string | undefined, title: string, artist: string,
                                         target?: ReserveTarget): Promise<(() => void) | null> {
  if (!recordId || !app.modules.trading) return null;
  if (target) {
    // 副本已经入库：关联失败不能让表单停在错误上（重试会再建一张），改为提示
    try { await link(app, target.personId, target.itemId, recordId); return null; }
    catch (e) { return () => app.toast(`已入库，但没能记为预定：${e instanceof Error ? e.message : e}`, 'warn'); }
  }
  const hit = matchWanted(reservationsOf(app.state.settings), title, artist);
  return hit ? () => app.openDrawer({title: hit.personId === ME ? '这张你想要' : '这张有人预定', asForm: true, compact: true,
    content: <MatchPrompt personId={hit.personId} name={hit.name} item={hit.item} recordId={recordId}/>}) : null;
}

function MatchPrompt({personId, name, item, recordId}: {personId: string; name: string; item: ReserveItem; recordId: string}) {
  const app = useApp();
  const {error, saving, run} = useFormSubmit();
  const [r] = useState(() => app.rec(recordId));
  const mine = personId === ME;
  return <form onSubmit={e => { e.preventDefault(); void run(app, () => link(app, personId, item.id, recordId), mine ? '已记为入手' : `已记为${name}的预定`); }}>
    <div className="drawer-body">
      <p className="reserve-match-title">{mine ? '这张在你的想要清单里' : <><b>{name}</b>预定了这张</>}</p>
      {r ? <AlbumLine r={r} showCost={false}/> : null}
      <p className="reserve-hint">{mine ? '想要' : '预定'}：{itemLabel(item)}{item.requirement ? ` · ${item.requirement}` : ''}</p>
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      <button type="button" onClick={() => app.closeDrawer(true)}>不是这张</button>
      <button type="submit" className="primary" aria-busy={saving} disabled={saving}>{mine ? '记为已入手' : '记为已找到'}</button>
    </div>
  </form>;
}
