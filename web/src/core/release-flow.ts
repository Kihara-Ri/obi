// 添加专辑「发行版」一节的状态机（2026-12-08 定案）：必须先查；查不到给出下一步，连续两次没结果才开放手动录入。
// 纯函数：useReleaseLookup 持有状态并发请求，界面只读 flowPhase / flowStatus，不再各自拼判断。
import type {ReleaseCandidate, ReleaseInfo} from '../types';
import {SOURCE_LABEL, identityFromCandidate, identityOf, isDigitalReference, sourceOf} from './release-source';
import {indistinctGroup} from './release-group';

export type QueryKind = 'barcode' | 'catalog';
/** 手动录入的三种类型：实物待核对 / 资料库未收录的正式版 / 私版·Bootleg。数字参考固定按「待核对」。 */
export type EntryKind = 'pending' | 'manual' | 'unofficial';
export const ENTRY_KINDS: {value: EntryKind; label: string}[] = [
  {value: 'pending', label: '待核对'}, {value: 'manual', label: '未收录的正式版'}, {value: 'unofficial', label: '非官方发行'},
];
export const ENTRY_HINT: Record<EntryKind, string> = {
  pending: '先入库，之后再找到对应的发行版',
  manual: '资料库没有这一版，按实物填写',
  unofficial: '私版 / Bootleg，版本说明里写明来源',
};
/** 来源暂时不可用时自动重试的等待（毫秒）：共查 1 + 2 次 */
export const RETRY_DELAYS = [1500, 3000];
/** 第几次没查到（含重试后仍不可用）开放手动录入 */
export const MANUAL_AFTER = 2;

export type Outcome =
  | {kind: 'found'; count: number; note: string; lead: string}
  | {kind: 'none'; note: string}
  | {kind: 'unavailable'; note: string}
  | {kind: 'invalid'; message: string};

export type LookupState =
  | {phase: 'idle'}
  | {phase: 'searching'; kind: QueryKind; retry: number}
  | {phase: 'choosing'; count: number; note: string; lead: string}
  | {phase: 'missed'; kind: QueryKind; note: string}
  | {phase: 'unavailable'; kind: QueryKind; note: string}
  | {phase: 'invalid'; message: string};

export interface Flow {state: LookupState; attempts: number; queries: string[]}
export const FLOW_START: Flow = {state: {phase: 'idle'}, attempts: 0, queries: []};

export type FlowEvent =
  | {type: 'start'; kind: QueryKind; query: string}
  | {type: 'retry'; kind: QueryKind; retry: number}
  | {type: 'result'; kind: QueryKind; outcome: Outcome}
  | {type: 'reset'};

/** 查不到 / 不可用才计一次；格式不对不算（还没真正查）。同一号码重复查也算，避免卡在原地。 */
export function flowStep(flow: Flow, event: FlowEvent): Flow {
  switch (event.type) {
    case 'start': return {...flow, state: {phase: 'searching', kind: event.kind, retry: 0},
      queries: [...flow.queries, event.kind + ':' + event.query]};
    case 'retry': return {...flow, state: {phase: 'searching', kind: event.kind, retry: event.retry}};
    case 'reset': return {...flow, state: {phase: 'idle'}};
    case 'result': {
      const o = event.outcome;
      if (o.kind === 'found') return {...flow, state: o.count ? {phase: 'choosing', count: o.count, note: o.note, lead: o.lead}
        : {phase: 'missed', kind: event.kind, note: o.note}, attempts: o.count ? flow.attempts : flow.attempts + 1};
      if (o.kind === 'invalid') return {...flow, state: {phase: 'invalid', message: o.message}};
      return {...flow, attempts: flow.attempts + 1,
        state: o.kind === 'none' ? {phase: 'missed', kind: event.kind, note: o.note} : {phase: 'unavailable', kind: event.kind, note: o.note}};
    }
  }
}

/** 是否开放「手动录入」：没网时直接开放（只能按待核对）；否则至少查过 MANUAL_AFTER 次都没结果。 */
export const manualOffered = (flow: Flow, offline: boolean) => offline || flow.attempts >= MANUAL_AFTER;

/** 这张副本当前的手动录入类型；绑定了数字参考按「待核对」。没有手动类型返回 null。 */
export function entryKindOf(info: ReleaseInfo): EntryKind | null {
  if (info.unofficial === '1') return 'unofficial';
  if (info.pendingRelease === '1' || (identityOf(info) && isDigitalReference(info))) return 'pending';
  if (info.manualRelease === '1' && !identityOf(info)) return 'manual';
  return null;
}

/** 切换手动类型对应的标记（数字参考保留身份，只加待核对标记）。 */
export function entryFlags(kind: EntryKind): Pick<ReleaseInfo, 'manualRelease' | 'pendingRelease' | 'unofficial'> {
  return {manualRelease: kind === 'pending' ? '' : '1', pendingRelease: kind === 'pending' ? '1' : '', unofficial: kind === 'unofficial' ? '1' : ''};
}

/** 整节的阶段：检索 / 选版本优先；否则看副本已是手动录入还是已绑定；都不是才看最近一次查询的结果。 */
export type Phase = 'idle' | 'searching' | 'choosing' | 'missed' | 'unavailable' | 'invalid' | 'bound' | 'entry';
export function flowPhase(flow: Flow, info: ReleaseInfo): Phase {
  const p = flow.state.phase;
  if (p === 'searching' || p === 'choosing') return p;
  if (entryKindOf(info)) return 'entry';
  if (identityOf(info)) return 'bound';
  return p;
}

/** 状态行文案：一句话说清现在怎样、下一步做什么；不重复来源名。 */
export function flowStatus(flow: Flow, offline: boolean): string {
  const s = flow.state;
  const more = manualOffered(flow, offline);
  switch (s.phase) {
    case 'searching': return s.retry ? `资料库没有答复，第 ${s.retry + 1} 次重试…` : '';
    case 'choosing': return (s.lead === 'digital' ? `仅找到 ${s.count} 条数字参考` : `${s.lead} ${s.count} 个版本，请选择`)
      + (s.note ? ` · ${s.note} 没连上` : '');
    case 'missed':
      if (more) return s.kind === 'barcode' ? '条码还是查不到，可以手动录入' : '这个编号也查不到，可以手动录入';
      return s.kind === 'barcode' ? '条码查不到，试试唱片编号（侧标或背面的编号，如 SRCL-1234）' : '这个编号查不到，核对一下再查一次';
    case 'unavailable': return offline ? '当前没有网络，可以先按待核对录入' : '资料库暂时不可用' + (s.note ? `（${s.note}）` : '');
    case 'invalid': return s.message;
    default: return offline ? '当前没有网络，可以先按待核对录入' : '';
  }
}

/** 候选一句话的开头：全是数字参考 → 'digital'；本地账本命中 → 本地已确认；都不来自 MusicBrainz → 写出来源。 */
function leadOf(candidates: ReleaseCandidate[], sources: Record<string, string>): string {
  if (candidates.every(c => identityFromCandidate(c).catalogKind === 'digital')) return 'digital';
  if (sources.local === 'found') return '本地已确认';
  return candidates.every(c => sourceOf(c) !== 'musicbrainz') ? `${SOURCE_LABEL[sourceOf(candidates[0])]} 找到` : '找到';
}

/** 一次请求的结果归类：有候选即找到；没有候选但有来源出错 → 暂不可用（自动重试）；否则查不到。
 *  找到时的数目按列表里的卡片算：只差地区 / 日期的一组算一张；附注只写没连上的资料库名。 */
export function outcomeOf(candidates: ReleaseCandidate[], sources: Record<string, string> = {}): Outcome {
  const note = failedSources(sources);
  if (candidates.length) {
    const group = indistinctGroup(candidates).length;
    return {kind: 'found', count: candidates.length - (group ? group - 1 : 0), note: failedNames(sources), lead: leadOf(candidates, sources)};
  }
  return note ? {kind: 'unavailable', note} : {kind: 'none', note: ''};
}

/** 出错的资料库名（「Discogs、MusicBrainz」）；都正常返回空串。 */
export function failedNames(sources: Record<string, string> = {}): string {
  return Object.entries(sources).filter(([, s]) => s !== 'none' && s !== 'found').map(([key]) => SOURCE_NAME[key] ?? key).join('、');
}

/** 请求失败的归类：断网 / 超时 / 5xx / 全部来源不可用 → 暂不可用；其余（号码格式等）按输入问题。 */
export function failureOf(error: unknown, timedOut: boolean): Outcome {
  const message = error instanceof Error ? error.message : String(error);
  const status = (error as {status?: number} | null)?.status;
  if (timedOut) return {kind: 'unavailable', note: '查询超时'};
  if (status === undefined || status >= 500 || /暂时不可用/.test(message)) return {kind: 'unavailable', note: ''};
  return {kind: 'invalid', message};
}

export const SOURCE_NAME: Record<string, string> = {...SOURCE_LABEL, local: '本地'};
/** 出错的来源与原因；原因里已带来源名（「Discogs 暂时不可用」）时不再加前缀。都正常返回空串。 */
export function failedSources(sources: Record<string, string> = {}): string {
  return Object.entries(sources).filter(([, s]) => s !== 'none' && s !== 'found').map(([key, s]) => {
    const name = SOURCE_NAME[key] ?? key;
    return s.startsWith(name) ? s : `${name}：${s}`;
  }).join('；');
}
