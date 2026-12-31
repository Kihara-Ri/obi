// 发行版检索：条码 / 唱片编号 → 各资料库 → 用户确认版本 → 带入资料与封面。
// 状态走 core/release-flow 的状态机：必须先查；来源暂不可用自动重试两次；连续两次没结果才开放手动录入（没网直接开放，只能待核对）。
import {useEffect, useReducer, useRef, useState} from 'react';
import {api} from '../../core/api';
import {serverOffline} from '../../core/backend';
import {isLookupMedium, isMedium, MEDIUM_FORMAT, reportedMedium, type LookupMedium} from '../../core/medium';
import {copyRegion} from '../../core/record-requirements';
import {FLOW_START, RETRY_DELAYS, entryFlags, entryKindOf, failureOf, flowStep, manualOffered, outcomeOf,
  type EntryKind, type Outcome, type QueryKind} from '../../core/release-flow';
import {identityFromId, isDigitalReference} from '../../core/release-source';
import {collapseSame} from '../../core/release-merge';
import type {AlbumRecord, ReleaseCandidate, ReleaseInfo} from '../../types';
import {initialPackaging, type FormCtx} from './context';
import {identityOf, pickRelease, refreshRelease} from './pickRelease';
import type {CoverSearch} from './useCoverSearch';
import {barcodeError, useBarcodeRecheck} from './useBarcodeRecheck';
import {useLookupResults} from './useLookupResults';
import {useOffline} from './useOffline';

interface LookupResult {candidates: ReleaseCandidate[]; sources?: Record<string, string>}
const TIMEOUT = 70000;   // 后端各来源有自己的超时；这里兜底，连接卡死时不一直停在「查询中」

/** 选定发行版后仍要在实物上确认的项：资料库没给介质 / 地区时才问（问了就一直显示，选完不收起）。 */
const asks = (info: ReleaseInfo) => ({medium: !reportedMedium(info), region: !copyRegion(info)});

export function useReleaseLookup(ctx: FormCtx, cover: CoverSearch, r: AlbumRecord | undefined) {
  const {v, set, setV, live, dirty, formRef} = ctx;
  const initial = r?.releaseInfo ?? ctx.base.current.releaseInfo ?? {};
  const [barcode, setBarcode] = useState(initial.barcode || '');
  const [catalogNumber, setCatalogNumber] = useState(initial.catalogNumber || '');
  const [mode, setModeState] = useState<QueryKind>(initial.catalogNumber && !initial.barcode ? 'catalog' : 'barcode');
  const [medium, setMediumState] = useState<LookupMedium>('auto');
  const [candidates, setCandidates] = useState<ReleaseCandidate[]>([]);
  const [busy, setBusy] = useState(false);              // 读取所选版本详情 / 核对旧绑定
  const [message, setMessage] = useState('');           // 选用 / 补全时的一句进度
  const [verification, setVerification] = useState<'verified' | 'pending' | 'failed'>('verified');
  const [flow, dispatch] = useReducer(flowStep, FLOW_START);
  const [ask, setAsk] = useState(() => r ? asks(initial) : {medium: false, region: false});
  const offline = useOffline();
  const sequence = useRef(0);
  const abort = useRef<AbortController | null>(null);
  const inflight = useRef<{key: string; promise: Promise<Outcome | null>} | null>(null);
  const searchedBarcode = useRef('');
  // 修改条码后，只有旧发行版 ID 经校验通过、或用户从新候选中确认，才有可信身份。
  const verified = useRef(identityOf(initial));
  const results = useLookupResults();
  const kept = useRef<Partial<ReleaseInfo>>({});  // 同版多地区字段随身份清掉；原版本复核通过时还原
  const entry = entryKindOf(v.releaseInfo);
  const searching = flow.state.phase === 'searching';

  const reset = () => {
    ++sequence.current; abort.current?.abort(); inflight.current = null; searchedBarcode.current = '';
    setBusy(false); cover.setBusy(false); setCandidates([]); setMessage('');
    results.clear();
    if (searching || flow.state.phase === 'choosing' || flow.state.phase === 'invalid') dispatch({type: 'reset'});
  };
  const setMode = (next: QueryKind) => { if (next !== mode) { reset(); setModeState(next); setVerification('verified'); } };

  const changeBarcode = (raw: string) => {
    const next = raw.normalize('NFKC').replace(/[^0-9]/g, '');
    reset(); setBarcode(next);
    const prior = live.current.releaseInfo;
    if (entry) { set({releaseInfo: {...prior, barcode: next}}); dirty(); return; }
    setVerification('pending');
    if (identityOf(prior)) kept.current = {regionCandidates: prior.regionCandidates, alternateReleaseIds: prior.alternateReleaseIds, catalogKind: prior.catalogKind};
    set({releaseInfo: {...prior, barcode: next, ...identityFromId('')}});   // 校验期间保留已有曲目
    dirty();
  };
  const changeCatalogNumber = (value: string) => {
    reset(); setCatalogNumber(value);
    const prior = live.current.releaseInfo;
    if (entry) { set({releaseInfo: {...prior, catalogNumber: value}}); dirty(); return; }
    if (value !== prior.catalogNumber) { set({releaseInfo: {...prior, ...identityFromId(''), tracklist: [], media: []}}); dirty(); }
  };

  /** 一次请求（不含重试）；迟到或被取消的返回 null。 */
  const request = async (kind: QueryKind, value: string, seq: number, source?: string): Promise<{outcome: Outcome; candidates: ReleaseCandidate[]} | null> => {
    const controller = abort.current = new AbortController();
    const timer = window.setTimeout(() => controller.abort(), TIMEOUT);
    try {
      const result = await api<LookupResult>(kind === 'barcode' ? 'catalog/barcode' : 'catalog/number',
        {...(kind === 'barcode' ? {barcode: value} : {catalogNumber: value}), medium, ...(source ? {source} : {})},
        {signal: controller.signal});
      // 同一版本的重复条目先合并（core/release-merge），数目与列表都按合并后的算
      const list = collapseSame(result.candidates);
      if (seq === sequence.current) results.record(kind, value, result.sources ?? {});
      return seq === sequence.current ? {outcome: outcomeOf(list, result.sources), candidates: list} : null;
    } catch (error) {
      return seq === sequence.current ? {outcome: failureOf(error, controller.signal.aborted), candidates: []} : null;
    } finally { window.clearTimeout(timer); }
  };

  /** 统一的检索入口（按钮、回车、扫码、条码输满后的自动检索共用）；相同查询进行中时复用同一次请求。返回最终结果。 */
  const search = (kind: QueryKind, raw: string): Promise<Outcome | null> => {
    const value = raw.trim();
    const key = kind + ':' + medium + ':' + value;
    if (inflight.current?.key === key) return inflight.current.promise;
    reset();
    const invalid = kind === 'barcode' ? barcodeError(value) : value.length < 2 || value.length > 80 ? '请输入完整的唱片编号' : '';
    if (invalid) {
      const outcome: Outcome = {kind: 'invalid', message: invalid};
      dispatch({type: 'result', kind, outcome}); setVerification(p => p === 'pending' ? 'failed' : p);
      return Promise.resolve(outcome);
    }
    const seq = sequence.current;
    const current = () => seq === sequence.current && !!formRef.current?.isConnected;
    dispatch({type: 'start', kind, query: value});
    const promise = (async () => {
      let got = await request(kind, value, seq);
      for (let retry = 1; got?.outcome.kind === 'unavailable' && retry <= RETRY_DELAYS.length && !serverOffline(); retry++) {
        dispatch({type: 'retry', kind, retry});
        await new Promise(done => window.setTimeout(done, RETRY_DELAYS[retry - 1]));
        if (!current()) return null;
        got = await request(kind, value, seq);
      }
      if (!got || !current()) return null;
      inflight.current = null;
      if (kind === 'barcode') { searchedBarcode.current = value; setVerification(p => p === 'pending' ? 'failed' : p); }
      setCandidates(got.candidates);
      dispatch({type: 'result', kind, outcome: got.outcome});
      // 条码第一次查不到：输入框换成唱片编号，条码仍记着（手动录入时一并保存）
      if (kind === 'barcode' && got.outcome.kind === 'none') { setModeState('catalog'); setCatalogNumber(''); }
      return got.outcome;
    })();
    inflight.current = {key, promise};
    return promise;
  };
  const lookup = () => search(mode, mode === 'barcode' ? barcode : catalogNumber);
  /** 取消检索：丢掉这次请求回到查询前；改条码触发的自动检索被取消时按未核对处理。 */
  const cancelSearch = () => { reset(); dispatch({type: 'reset'}); setVerification(p => p === 'pending' ? 'failed' : p); };
  useEffect(() => () => { ++sequence.current; abort.current?.abort(); }, []);
  useBarcodeRecheck({barcode, pending: verification === 'pending', verified, sequence, abort, formRef,
    isSearching: () => !!inflight.current, setBusy,
    onInvalid: text => { setVerification('failed'); dispatch({type: 'result', kind: 'barcode', outcome: {kind: 'invalid', message: text}}); },
    search: number => void search('barcode', number),
    onVerified: (number, releaseId, barcodeConfirmedByUser) => {
      setV(prev => ({...prev, releaseInfo: {...prev.releaseInfo, barcode: number, ...identityFromId(releaseId), ...kept.current, barcodeConfirmedByUser}}));
      setVerification('verified'); setBusy(false);
    },
  });

  /** 手动录入：带上已输入的条码 / 编号与实物观察，清掉资料库身份；类型之后可在卡片里改。 */
  const enterManual = (kind: EntryKind) => {
    reset(); dispatch({type: 'reset'}); verified.current = ''; setVerification('verified');
    const info = live.current.releaseInfo;
    const {countryOverride, matrix, extras, observations, edition} = info;
    const format = reportedMedium(info) ? info.format : medium === 'auto' ? '' : MEDIUM_FORMAT[medium];
    set({releaseInfo: {countryOverride, matrix, extras, observations, edition, barcode: barcode.trim(),
      catalogNumber: catalogNumber.trim(), format, ...identityFromId(''), ...entryFlags(kind)}});
    dirty();
  };
  /** 已在手动录入里改类型；数字参考只能是待核对（保留作品身份）。 */
  const setEntryKind = (kind: EntryKind) => {
    if (kind === entry || isDigitalReference(v.releaseInfo)) return;
    set({releaseInfo: {...live.current.releaseInfo, ...entryFlags(kind)}}); dirty();
  };
  /** 新增时退出手动录入回到查询：已填名称 / 艺人保留，已查过的次数也保留。 */
  const leaveManual = () => { set({releaseInfo: {...live.current.releaseInfo, manualRelease: '', pendingRelease: '', unofficial: ''}}); dirty(); };

  const picked = (info: ReleaseInfo) => { dispatch({type: 'reset'}); results.settle(); setAsk(asks(info)); };
  const deps = {ctx, cover, sequence, verified, setBusy, setMessage, setBarcode, setCatalogNumber, setCandidates, setVerification, medium, picked};
  const chooseRelease = (c: ReleaseCandidate, group?: ReleaseCandidate[], code?: string) => {
    results.hold(flow.state, candidates, c.id);
    return pickRelease(c, deps, group, code, searchedBarcode.current);
  };
  const refreshReleaseMetadata = () => refreshRelease(deps);

  /** 检索筛选的介质：查过的号码按新筛选重查。 */
  const requery = useRef(false);
  const setMedium = (next: string) => {
    if (!isLookupMedium(next) || next === medium) return;
    const p = flow.state.phase;
    requery.current = p === 'choosing' || p === 'missed' || p === 'unavailable';
    reset(); setMediumState(next);
  };
  useEffect(() => { if (requery.current) { requery.current = false; void lookup(); } }, [medium]);
  /** 实物介质（手动录入，或资料库没给介质的版本）。 */
  const chooseMedium = (next: string) => {
    const info = live.current.releaseInfo;
    if (!isMedium(next) || reportedMedium(info) === next) return;
    const releaseInfo = {...info, format: MEDIUM_FORMAT[next], ...(entry ? {media: []} : {})};
    set({releaseInfo, ...(!entry && !live.current.version ? {version: initialPackaging(releaseInfo)} : {})}); dirty();
  };

  return {flow, offline, manualOffered: manualOffered(flow, offline), entry, ask, medium, setMedium, chooseMedium,
    mode, setMode, barcode, catalogNumber, setCatalogNumber, candidates, busy, message, verification,
    changeBarcode, changeCatalogNumber, lookup, search, cancelSearch,
    enterManual, setEntryKind, leaveManual, chooseRelease, refreshReleaseMetadata,
    sources: results.sources, retrying: results.retrying, previous: results.previous,
    ...results.actions({sequence, request, mode, setCandidates, dispatch}),
    retryDetail: () => refreshRelease(deps, identityOf(live.current.releaseInfo))};
}
export type ReleaseLookup = ReturnType<typeof useReleaseLookup>;
