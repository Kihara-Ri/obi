// 用户确认候选发行版：并行取详情与封面，把版本身份、资料与封面带入表单（旧查询结果随序号作废）。
import type {Dispatch, MutableRefObject, SetStateAction} from 'react';
import {api} from '../../core/api';
import {copyPressing, displayReleaseTitle} from '../../core/release-metadata';
import {copyEvidence, copyReleaseInfo, identityFromCandidate, identityOf, isDigitalReference} from '../../core/release-source';
import {mergeCatalogDetails, withLookupMedium, type LookupMedium} from '../../core/medium';
import type {ReleaseCandidate, ReleaseInfo} from '../../types';
import {groupPressing, mergeGroup} from '../../core/release-group';
import {initialPackaging, type FormCtx} from './context';
import {matchReleaseCover} from './releaseCover';
import type {CoverSearch} from './useCoverSearch';

export {identityOf};


/** 只补当前缺失的字段，已有（含人工修改）的值保持不变。 */
export function fillMissing(current: ReleaseInfo, incoming: ReleaseInfo): ReleaseInfo {
  const merged = {...current};
  for (const [key, value] of Object.entries(incoming)) {
    const prior = merged[key as keyof ReleaseInfo];
    if ((!prior || Array.isArray(prior) && prior.length === 0) && value) Object.assign(merged, {[key]: value});
  }
  return merged;
}

export interface PickDeps {
  ctx: FormCtx; cover: CoverSearch;
  sequence: MutableRefObject<number>; verified: MutableRefObject<string>;
  setBusy: Dispatch<SetStateAction<boolean>>;
  setMessage: Dispatch<SetStateAction<string>>; setBarcode: Dispatch<SetStateAction<string>>;
  setCatalogNumber: Dispatch<SetStateAction<string>>; setCandidates: Dispatch<SetStateAction<ReleaseCandidate[]>>;
  setVerification: Dispatch<SetStateAction<'verified' | 'pending' | 'failed'>>;
  /** 所选介质：服务端核对这一版确实有这种介质 */
  medium: LookupMedium;
  /** 版本资料已写进表单（封面可能还在找） */
  picked: (info: ReleaseInfo) => void;
}

/** group：用户按「看不出区别」把这几个候选当同一版保存，candidate 是其中的代表。 */
export async function pickRelease(candidate: ReleaseCandidate, d: PickDeps, group?: ReleaseCandidate[], barcode?: string, observedBarcode?: string) {
  const {ctx, cover, sequence, verified} = d;
  const {v, set, dirty, formRef} = ctx;
  const seq = ++sequence.current;
  const current = () => seq === sequence.current && !!formRef.current?.isConnected;
  const identity = identityFromCandidate(candidate);
  const changed = candidate.id !== identityOf(v.releaseInfo);
  // 封面只依赖候选的标题与艺人，与曲目详情并行查找，不必等详情返回。
  // 已有封面（含旧记录里本来就正确的封面）一律保留：只在没有封面时自动匹配，想换封面由用户点「重新匹配」。
  // 上一版自动配的图不代表这一版：改选时换掉。用户自己点选或上传的保留。
  const replace = changed && cover.auto.current;
  if (replace) {
    cover.auto.current = false;
    ctx.base.current = {...ctx.base.current, cover: '', coverSource: undefined};
    cover.setHasCover(false);
  }
  const coverTask = !cover.hasCover || replace
    ? matchReleaseCover(candidate, () => seq === sequence.current) : null;
  d.setBusy(true); d.setMessage('读取曲目与资料…');
  let releaseInfo: ReleaseInfo = {...candidate.releaseInfo, ...identity, ...(observedBarcode ? {barcode: observedBarcode} : {})};
  let detailUnavailable = false;
  if (releaseInfo.barcodeConfirmedByUser !== '1') {
    try {
      const detail = await api<{releaseInfo: ReleaseInfo}>('release-details?id=' + encodeURIComponent(candidate.id) + '&medium=' + d.medium);
      releaseInfo = mergeCatalogDetails(releaseInfo, detail.releaseInfo);
    } catch { detailUnavailable = true; } // 曲目请求失败时保留精确匹配的基本资料。
  }
  if (!current()) return;
  releaseInfo = {...withLookupMedium(copyReleaseInfo(candidate, releaseInfo), d.medium), ...copyEvidence(ctx.live.current.releaseInfo)};
  if (group) releaseInfo = mergeGroup(releaseInfo, candidate, group);
  if (barcode && identity.ndlBibId) {
    releaseInfo = {...releaseInfo, barcode, barcodeConfirmedByUser: '1'};
  }
  d.setBarcode(releaseInfo.barcode || '');
  d.setCatalogNumber(releaseInfo.catalogNumber || '');
  verified.current = candidate.id;
  d.setVerification('verified');
  const reference = isDigitalReference(releaseInfo);
  set({title: displayReleaseTitle(candidate.title), artist: candidate.artist || ctx.live.current.artist,
    version: reference ? ctx.live.current.version : initialPackaging(releaseInfo),
    // 地区归类只是元数据；侧标仍是副本实物属性。
    pressing: group && !releaseInfo.countryOverride ? groupPressing(group) : copyPressing(releaseInfo), releaseInfo,
    ...(changed && !reference ? {packaging: null} : {})});
  d.setCandidates([]);
  d.setMessage(detailUnavailable ? '曲目详情暂不可用' : '');
  d.setBusy(false);
  d.picked(releaseInfo);
  if (!coverTask) cover.setCoverStatus('保留现有封面');
  else if (!await applyCover(coverTask, ctx, cover, current)) return;
  dirty();
}

/** 旧记录「从 MusicBrainz 补全缺失发行资料」：只补空字段，人工修改保持不变；不核对介质（资料已是这一版的）。 */
export async function refreshRelease(d: PickDeps, retryId?: string) {
  const {v, set, live, dirty, formRef} = d.ctx;
  const id = retryId || v.releaseInfo.musicBrainzReleaseId;
  if (!id) return;
  const seq = ++d.sequence.current;
  const current = () => seq === d.sequence.current && !!formRef.current?.isConnected;
  d.setBusy(true); d.setMessage('补全资料中…');
  try {
    const result = await api<{releaseInfo: ReleaseInfo}>('release-details?id=' + encodeURIComponent(id));
    if (!current() || identityOf(live.current.releaseInfo) !== id) return;
    const merged = fillMissing(live.current.releaseInfo, result.releaseInfo);
    d.setBarcode(merged.barcode || '');
    d.setCatalogNumber(merged.catalogNumber || '');
    set({releaseInfo: merged, version: live.current.version || merged.packaging || '',
      pressing: copyPressing(merged, live.current.pressing)});
    d.setMessage('已补全缺失资料，人工修改保持不变');
    dirty();
  } catch (error) {
    if (current()) d.setMessage(error instanceof Error ? error.message : String(error));
  } finally { if (current()) d.setBusy(false); }
}

/** 把自动匹配到的封面写进表单：只有找到新封面才写入，没找到时保持无封面，不会动任何已有封面。
 * 「选用此版本」与从查询页「以此入库」带入的新表单共用。返回 false 表示表单已换了别的版本或已关闭。 */
export async function applyCover(task: ReturnType<typeof matchReleaseCover>, ctx: FormCtx, cover: CoverSearch,
                                 current: () => boolean): Promise<boolean> {
  cover.setCandidates([]);
  cover.setCoverStatus('查找中…');
  cover.setBusy(true);
  const found = await task;
  if (!current()) return false;
  cover.setBusy(false);
  if (found) {
    if (found.cover) {
      ctx.base.current = {...ctx.base.current, cover: found.cover, coverSource: found.coverSource};
      cover.auto.current = true;
      cover.setHasCover(true);
    }
    cover.setCoverStatus(found.status);
    if (!found.cover) cover.requestFind();
  }
  return true;
}
