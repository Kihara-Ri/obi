// 发行版检索区块：一个输入框（条码 / 唱片编号）+ 检索进度卡 + 状态卡（第一行图形 + 一句话，第二行操作按钮）+ 候选 / 已确认摘要。
// 状态全部来自 core/release-flow 的 flowPhase：必须先查；查不到给下一步；连续两次没结果才出现「手动录入」。
import {focusInPlace} from '../../components/ui/KeyboardFocus/useInPlaceFields';
import {useId, useRef, useState, type ReactNode} from 'react';
import {Chevron} from '../../components/ui/Chevron';
import {Collapse} from '../../components/ui/Collapse';
import {Seg} from '../../components/ui/Seg';
import {isPlainEnter} from '../../core/ime';
import {BarcodeScanner, ScanField} from '../../components/BarcodeScanner';
import {ReleaseSummary, sourceName} from '../../components/ReleaseCandidateCard/ReleaseCandidateCard';
import {LookupProgress} from '../../components/LookupProgress/LookupProgress';
import type {CoverOrigin} from '../../core/version-cover';
import {identityOf, sourceUrl} from '../../core/release-source';
import {classify, lookupSources} from '../../core/lookup';
import {LOOKUP_MEDIUM_OPTIONS} from '../../core/medium';
import {ENTRY_KINDS, flowPhase, flowStatus, type Phase} from '../../core/release-flow';
import {useLatched} from '../../hooks/useLatched';
import {CoverPanel} from './CoverPanel';
import {SourceRows, sourceFailed} from './SourceRows';
import {CandidateList} from './RegionGroup';
import {ReleaseChoice} from './ReleaseChoice';
import {usePhotoLookup, type PhotoLookupSource} from './usePhotoLookup';
import type {CoverSearch} from './useCoverSearch';
import type {RecordValues} from './context';
import type {ReleaseLookup} from './useReleaseLookup';
import './ReleaseLookupSection.css';

const MARK: Record<Phase, string> = {idle: '!', searching: '', choosing: '', missed: '!', unavailable: '!', invalid: '!', bound: '✓', entry: '✎'};
// 只含数字、空格、连字符的输入按条码处理，其余按唱片编号（与 core/lookup 的 classify 一致）
const kindOf = (raw: string) => /^[\d\s-]*$/.test(raw.normalize('NFKC')) ? 'barcode' : 'catalog';

/** 版本卡「更正资料」：show 时卡片底部出现按钮，open 时展开 body */
export interface ReleaseFixSlot {show: boolean; open: boolean; onToggle: () => void; body: ReactNode}

export function ReleaseLookupSection({v, lookup: L, cover, coverSrc, coverOrigin, photoSources = [], canLeaveManual, fix}: {
  v: RecordValues; lookup: ReleaseLookup; cover: CoverSearch; coverSrc: string; coverOrigin?: CoverOrigin | null;
  fix?: ReleaseFixSlot;
  /** 已就绪的实物照片（key 标识同一张，src 可直接加载）；输入框为空时自动从中识别条码 */
  photoSources?: PhotoLookupSource[];
  /** 新增时手动录入可退回查询；编辑已有记录不提供，避免改动既有标记 */
  canLeaveManual?: boolean;
}) {
  const info = v.releaseInfo;
  const field = useRef<HTMLInputElement>(null);
  const statusId = useId();
  const [scanning, setScanning] = useState(false);
  const [coverOpen, setCoverOpen] = useState(false);
  const text = L.mode === 'barcode' ? L.barcode : L.catalogNumber;
  // 条码查不到后输入框换成唱片编号：此时输入一律按编号，避免把记下的条码改掉
  const change = (raw: string) => {
    photo.edited();
    const kind = L.mode === 'catalog' && L.barcode ? 'catalog' : kindOf(raw);
    L.setMode(kind);
    if (kind === 'barcode') L.changeBarcode(raw); else L.changeCatalogNumber(raw);
  };
  const run = async (kind: 'barcode' | 'catalog', value: string) => {
    const intent = new AbortController();
    const moved = () => intent.abort();
    for (const event of ['pointerdown', 'keydown', 'focusin']) {
      document.addEventListener(event, moved, {capture: true, signal: intent.signal});
    }
    try {
      const outcome = await L.search(kind, value);
      if (!intent.signal.aborted && kind === 'barcode' && outcome?.kind === 'none') focusInPlace(field.current);
    } finally { intent.abort(); }
  };
  // 回车 / 查询：编号模式里输入了完整条码，按条码查
  // 空框（如条码刚查不到、框已换成编号）不查，只把焦点放回输入框，不让「请输入完整的唱片编号」盖掉提示
  const submit = () => {
    if (!text.trim()) { field.current?.focus({preventScroll: true}); return; }
    field.current?.blur();
    const parsed = classify(text);
    if (L.mode === 'catalog' && parsed.ok && parsed.kind === 'barcode') {
      L.setMode('barcode'); L.changeBarcode(parsed.value); void run('barcode', parsed.value);
    } else void run(L.mode, text);
    window.setTimeout(() => document.getElementById('record-lookup')?.scrollIntoView({block: 'start', behavior: 'smooth'}), 120);
  };
  const scanned = (code: string) => { setScanning(false); L.setMode('barcode'); L.changeBarcode(code); void run('barcode', code); };
  const checking = L.busy || L.verification === 'pending';
  const photo = usePhotoLookup(photoSources, !text && !checking, scanned);
  const photoHit = useLatched(photo.hit, !!photo.hit);

  const phase = flowPhase(L.flow, info);
  const searching = L.flow.state.phase === 'searching';
  const retry = L.flow.state.phase === 'searching' ? L.flow.state.retry : 0;
  const reference = phase === 'entry' && !!identityOf(info);   // 只找到数字参考：作品资料可用，实体版本待核对
  const link = sourceUrl(info);
  const linkTo = <a className="lookup-source" href={link} target="_blank" rel="noopener noreferrer" aria-label={`在 ${sourceName(info)} 查看`}>{sourceName(info)} ↗</a>;
  const entryLabel = ENTRY_KINDS.find(k => k.value === L.entry)?.label;
  const status = checking ? L.message || '校验中…'
    : phase === 'bound' ? <>{L.message ? L.message + ' · ' : '已确认 · '}{linkTo}</>
    : reference ? <>作品已找到 · 实体版本待核对 · {linkTo}</>
    : phase === 'entry' ? `手动录入 · ${entryLabel}` : flowStatus(L.flow, L.offline);
  const offerManual = L.manualOffered && !L.entry && (phase === 'missed' || phase === 'unavailable' || phase === 'idle' || phase === 'invalid');
  const detailMissing = L.message === '曲目详情暂不可用';
  const actions = !checking && (detailMissing || phase === 'unavailable' || offerManual || (phase === 'entry' && !!canLeaveManual && !reference));
  const shownStatus = useLatched({status, phase, actions}, !!status && !searching);
  const choices = useLatched(L.candidates, phase === 'choosing');
  const progress = useLatched({kind: L.flow.state.phase === 'searching' ? L.flow.state.kind : 'barcode' as const, retry}, searching);
  const summary = (phase === 'bound' || phase === 'entry') && !!(v.title && (v.artist || info.ndlBibId)) && !checking;
  const mark = checking ? '' : MARK[shownStatus.phase];
  const partial = !searching && (phase === 'choosing' || phase === 'missed' || phase === 'unavailable')
    && Object.values(L.sources).some(sourceFailed);
  const rows = useLatched(L.sources, partial);
  const canBack = !!L.previous && phase === 'bound' && !checking;
  return (
    <section className="record-barcode-entry form-section">
      <div className="lookup-head">
        <label className="lookup-label" htmlFor="record-lookup">发行版</label>
        <Collapse open={phase !== 'bound' && phase !== 'entry'} className="lookup-filter">
          <Seg className="seg-medium" ariaLabel="检索介质" disabled={searching} value={L.medium} options={LOOKUP_MEDIUM_OPTIONS} onValue={L.setMedium}/>
        </Collapse>
      </div>
      <div className="record-barcode-row">
        <ScanField onScan={() => setScanning(true)}>
          <input id="record-lookup" ref={field} className="lookup-field" aria-describedby={statusId}
            autoComplete="off" enterKeyHint="search" value={text}
            placeholder={L.mode === 'catalog' && L.barcode ? '唱片编号，如 SRCL-1234' : '条码或唱片编号'}
            onChange={e => change(e.target.value)} onKeyDown={e => { if (isPlainEnter(e)) { e.preventDefault(); submit(); } }}/>
        </ScanField>
        <button type="button" className="primary" aria-busy={searching} disabled={searching || checking} onClick={submit}>查询</button>
      </div>
      <Collapse id="record-photo-code" open={!!photo.hit}><p className="lookup-photo-read"><span role="status">{photoHit ? `照片条码 · ${photoHit.code}` : ''}</span>
        {photoHit?.suggested ? <button type="button" className="quiet" onClick={photo.accept}>使用照片条码</button> : null}</p></Collapse>
      <Collapse open={searching}>
        <LookupProgress sources={lookupSources(progress.kind, L.medium)} retry={progress.retry} onCancel={L.cancelSearch}/>
      </Collapse>
      <Collapse open={!!status && !searching}>
        <div className={`lookup-status is-${checking ? 'searching' : shownStatus.phase}`}>
          <p className="lookup-status-line">
            {checking ? <span className="lookup-spinner" aria-hidden="true"/>
              : <b aria-hidden="true">{shownStatus.phase === 'choosing' && L.flow.state.phase === 'choosing' ? L.flow.state.count : shownStatus.phase === 'choosing' ? '' : mark}</b>}
            <span id={statusId} className="lookup-status-text" key={shownStatus.phase} role="status">{shownStatus.status}</span>
          </p>
          <Collapse open={shownStatus.actions}>
            <div className="lookup-actions">
              {phase === 'unavailable' ? <button type="button" onClick={() => void L.lookup()}>重试</button> : null}
              {detailMissing ? <button type="button" onClick={() => void L.retryDetail()}>重读曲目</button> : null}
              {offerManual ? <button type="button" className="lookup-manual" onClick={() => L.enterManual('pending')}>
                手动录入<Chevron dir="right"/></button> : null}
              {phase === 'entry' && canLeaveManual && !reference ? <button type="button" className="quiet" onClick={L.leaveManual}>改回查询</button> : null}
            </div>
          </Collapse>
        </div>
      </Collapse>
      <Collapse open={partial}><SourceRows sources={rows} retrying={L.retrying} onRetry={s => void L.retrySource(s)}/></Collapse>
      <Collapse open={canBack}><div className="lookup-back"><button type="button" className="quiet" onClick={L.back}>
        ‹ 返回 {L.previous?.list.length ?? 0} 个结果</button></div></Collapse>
      <Collapse open={phase === 'choosing'}>
        {L.previous ? <div className="lookup-back"><button type="button" className="quiet" onClick={L.keepPicked}>保留刚才选的</button></div> : null}
        <CandidateList choices={choices} busy={L.busy} chosen={L.previous?.chosen} onGroup={(c, group) => void L.chooseRelease(c, group)}
          choice={c => <ReleaseChoice candidate={c} lookup={L}/>}/>
      </Collapse>
      <Collapse open={summary} className="lookup-confirmed collapse-overflow"><div className="rcc is-confirmed">
        <ReleaseSummary title={v.title} artist={v.artist} info={info} art={coverSrc} origin={coverOrigin} copy legacyPressing={v.pressing}
          source={phase === 'entry' && !reference ? entryLabel : undefined} url={phase === 'bound' || reference ? link : undefined}
          onArt={() => { const next = !coverOpen; setCoverOpen(next); if (next) void cover.findCover(); else cover.dismiss(); }}
          action={fix?.show ? <button type="button" className="quiet rcc-title-action" aria-expanded={fix.open} aria-controls="record-fix"
            onClick={fix.onToggle}>更正资料<Chevron open={fix.open}/></button> : null}/>
        <CoverPanel cover={cover} busy={cover.busy || cover.searching} open={coverOpen} onClose={() => setCoverOpen(false)}/>
        {fix ? <Collapse id="record-fix" className="collapse-overflow" open={fix.show && fix.open}>{fix.body}</Collapse> : null}
      </div></Collapse>
      {scanning ? <BarcodeScanner onDetect={scanned} onClose={() => setScanning(false)}/> : null}
    </section>
  );
}
