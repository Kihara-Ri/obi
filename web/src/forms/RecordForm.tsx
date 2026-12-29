// 添加 / 编辑专辑表单：先以条码 / 唱片编号确定发行版（连续查不到才可手动录入），再在「这一张」里确认实物；
// 底栏「还差 N 项」列出保存前还缺的项（口径见 core/record-requirements，服务端同一套），补齐才能保存。
import {useEffect, useRef, useState} from 'react';
import {api} from '../core/api';
import type {RecordMetadataSave} from '../core/record-metadata';
import {today} from '../core/format';
import {copyObi, metadataNeeds, newRecordNeeds, releaseSettled, type Need} from '../core/record-requirements';
import {identityOf} from '../core/release-source';
import {prefs} from '../core/prefs';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import type {AlbumRecord, Currency, ReleaseCandidate, Status} from '../types';
import {NeedChips} from '../components/NeedChips/NeedChips';
import {Collapse} from '../components/ui/Collapse';
import {Seg} from '../components/ui/Seg';
import {ShopField} from '../components/ShopField';
import {MoneyRow, TextareaField} from './fields';
import type {BatchCommon, BatchRow} from '../core/batch-purchases';
import {usePhotoSlots} from './PhotoSlots';
import {useFormSubmit} from './shared';
import {FormMessage} from './form-feedback';
import {focusNeed} from './focusNeed';
import {buildMetadataPayload, buildPayload} from './record/buildPayload';
import {initialValues, seedFields, type FormCtx, type RecordValues} from './record/context';
import {applyCover} from './record/pickRelease';
import {matchReleaseCover} from './record/releaseCover';
import {originOf} from '../core/version-cover';
import {MoneySection} from './record/MoneySection';
import {PhotoEntry} from './record/PhotoEntry';
import {CopyCard} from './record/CopyCard';
import {ReleaseFix} from './record/ReleaseDetails';
import {ReleaseLookupSection} from './record/ReleaseLookupSection';
import {useCostPreview} from './record/useCostPreview';
import {ME} from '../core/reservations';
import {afterRecordCreated, ReserveBanner, useReservePrefill, type ReserveTarget} from './record/ReserveLink';
import {useCoverSearch} from './record/useCoverSearch';
import {useRecordHints} from './record/useRecordHints';
import {useReleaseLookup} from './record/useReleaseLookup';
import {DraftBanner, useDraftLookup} from './record/DraftLink';
import {draftFields, type PurchaseDraft} from '../core/purchase-drafts';

/** seed：从「查询」页带入已核对的发行版；reserve：从预定页「找到了」打开，保存后记为已找到；draft：待确认买入。 */
export function openRecordForm(app: AppCtx, id?: string, seed?: ReleaseCandidate, reserve?: ReserveTarget, draft?: PurchaseDraft) {
  app.openDrawer({title: id ? '编辑专辑' : reserve ? '找到了 · 添加专辑' : draft ? '核对买入' : '添加专辑', asForm: true,
    content: <RecordForm id={id} seed={seed} reserve={reserve} draft={draft}/>});
}

type BatchEntry = {common: BatchCommon; collect: (row: BatchRow) => void; cancel: () => void};
export function RecordForm({id, seed, reserve, draft, batch}: {id?: string; seed?: ReleaseCandidate; reserve?: ReserveTarget; draft?: PurchaseDraft; batch?: BatchEntry}) {
  const app = useApp();
  const {modules} = app;
  const r = id ? app.rec(id) : undefined;
  const {error, saving, run, setError} = useFormSubmit();
  const formRef = useRef<HTMLFormElement>(null);
  const collecting = useRef(false);
  const [collectBusy,setCollectBusy] = useState(false);
  const base = useRef<Partial<AlbumRecord>>(r ? {...r} : {
    title: '', artist: '', price: '', date: modules.acquisition ? today() : '',
    currency: (prefs.get('currency', modules.circulation ? 'JPY' : 'CNY') as Currency) || 'CNY',
    location: modules.acquisition ? prefs.get('location', '') : '', fees: '0', actual: '', note: '',
    ...(seed ? seedFields(seed) : {}), ...(draft ? draftFields(draft, today()) : {}),
    ...(batch ? {currency: batch.common.currency, date: batch.common.date, location: batch.common.location} : {}),
  });
  const where: Status | null = batch ? batch.common.status : r ? null : !modules.circulation ? 'domestic' : (base.current.currency === 'CNY' ? 'domestic' : 'overseas');
  const [v, setV] = useState<RecordValues>(() => initialValues(base.current, where));
  const live = useRef(v); live.current = v;
  const dirty = () => app.setDrawerDirty(true);
  const ctx: FormCtx = {v, setV, live, base, dirty, formRef,
    set: patch => setV(prev => ({...prev, ...patch}))};
  const {set} = ctx;
  const cover = useCoverSearch(ctx, !!r?.cover);
  const lookup = useReleaseLookup(ctx, cover, r);
  useDraftLookup(lookup, draft);
  // 从查询页带入的版本：和「选用此版本」一样自动配封面（此版本自己的 → 同一张专辑的 → iTunes 数字封面）
  useEffect(() => {
    if (!seed || cover.hasCover) return;
    const before = base.current.cover;   // 期间用户自己换 / 上传了封面，或改选了别的版本：不再覆盖
    const alive = () => !!formRef.current?.isConnected && base.current.cover === before;
    void applyCover(matchReleaseCover(seed, alive), ctx, cover, alive).then(ok => { if (ok) dirty(); });
  }, []);   // eslint-disable-line react-hooks/exhaustive-deps
  const {hints, dupHint, onTitleInput, onArtistInput, applyHint} = useRecordHints(ctx, cover);
  const preview = useCostPreview(v, modules.acquisition && !id);
  const photos = usePhotoSlots(
    r ? Array.from({length: r.photoCount || 0}, (_, i) => ({existing: i})) : [], app.toast);
  const shipItem = (() => {
    const s = r?.shipmentId ? app.state.shipments.find(x => x.id === r.shipmentId) : undefined;
    return s && s.currency === 'JPY' ? s.items.find(i => i.recordId === id) : undefined;
  })();
  // 是否有实际改动：与打开表单时的快照逐字比对，改回原值会自动回到「未修改」态。
  // 照片槽只记序号/长度（data URL 太长），失败槽与保存口径一致地忽略。
  const sign = () => JSON.stringify([v, base.current.cover || '',
    photos.slots.map(p => 'existing' in p ? `e${p.existing}` : 'pending' in p ? 'p' : 'error' in p ? '' : `d${p.data.length}`)]);
  const pristine = useRef(sign());
  const edited = sign() !== pristine.current;
  useEffect(() => { app.setDrawerDirty(edited || !!batch); }, [edited, !!batch]);
  const info = v.releaseInfo;
  const mbId = info.musicBrainzReleaseId;
  const bound = !!identityOf(info) && !lookup.entry;
  // 专辑名 / 艺人：手动录入、编辑、只有书目资料时显示；资料库版本缺名称时也显示，好让人补上
  const showCredits = !!(id || lookup.entry || info.ndlBibId) || (releaseSettled(info) && !(v.title.trim() && v.artist.trim()));
  useReservePrefill(ctx, showCredits, reserve);
  const creditsInFix = !!id && bound;
  const [fixing, setFixing] = useState(false);
  const fixOpen = fixing || (creditsInFix && !(v.title.trim() && v.artist.trim()));
  // 还差的项：资料 + 买入（新增时）；条码改了还没核对完算发行版没定；读取资料 / 封面 / 照片处理中也要等
  const unverified = lookup.verification !== 'verified' || lookup.barcode !== (info.barcode || '');
  const required = id ? metadataNeeds(v) : newRecordNeeds(v, modules);
  const needs: (Need | {key: string; label: string; anchor: string})[] = [
    ...(unverified && !required.some(n => n.key === 'release') ? [{key: 'release', label: '发行版', anchor: '#record-lookup'}] : []),
    ...required,
    ...(lookup.busy ? [{key: 'reading', label: '读取发行资料中', anchor: '#record-lookup'}] : []),
    ...(cover.busy ? [{key: 'cover', label: '封面匹配中', anchor: '.lookup-confirmed'}] : []),
    ...(photos.hasPending ? [{key: 'photos', label: '照片处理中', anchor: '.record-photo-entry'}] : []),
  ];
  const goTo = (key: string) => focusNeed(formRef.current, needs.find(n => n.key === key)?.anchor ?? '');
  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    setError('');
    if (needs.length) { goTo(needs[0].key); return; }
    if (batch) {
      if (collecting.current) return;
      collecting.current = true; setCollectBusy(true);
      void photos.prepare().then(slots => batch.collect(buildPayload(base.current, {...v, obi: copyObi(v.obi, info)}, where, slots, true)))
        .catch(e => {setError(e instanceof Error ? e.message : String(e)); collecting.current=false; setCollectBusy(false);});
      return;
    }
    let prompt: (() => void) | null = null;   // 新专辑对上某条待找的预定：保存流程结束后弹出提示
    void run(app, async () => {
      const readyPhotos = await photos.prepare();
      const values = {...v, obi: copyObi(v.obi, info)};
      if (id) app.applyRecordMetadata(await api<RecordMetadataSave>('records/metadata',
        buildMetadataPayload(base.current, values, readyPhotos)));
      else prompt = await afterRecordCreated(app, (await api<{ids: string[]}>('records',
        buildPayload(base.current, values, where, readyPhotos, modules.acquisition))).ids?.[0], v.title, v.artist, reserve);
    }, reserve ? (reserve.personId === ME ? '已入库，记为已入手' : `已入库，记为${reserve.name}的预定`) : draft ? '已入账，草稿已清除' : '已保存', {backOnSave: !!id, refresh: !id}).then(() => prompt?.());
  };
  return (
    <form id="record-form" ref={formRef} onSubmit={submit} noValidate
          data-status={where || r?.status} data-cur={v.currency}>
      <div className="drawer-body" inert={saving || collectBusy}>
        <ReserveBanner target={reserve}/><DraftBanner draft={draft}/>
        <PhotoEntry ctx={ctx} photos={photos} recordId={r?.id ?? null}/>
        <h3 className="section-title form-group-title">专辑资料</h3>
        <ReleaseLookupSection canLeaveManual={!id} v={v} lookup={lookup} cover={cover} coverSrc={base.current.cover || ''} coverOrigin={originOf(base.current.coverSource)}
          fix={{show: bound, open: fixOpen, onToggle: () => setFixing(!fixOpen), body: <ReleaseFix ctx={ctx} credits={creditsInFix}
            onTitle={onTitleInput} onArtist={onArtistInput} extra={id && mbId ? <button type="button" className="quiet record-refresh-release"
              disabled={lookup.busy} onClick={() => void lookup.refreshReleaseMetadata()}>从 MusicBrainz 补全缺失发行资料</button> : null}/>}}
          photoSources={photos.slots.flatMap((p, i) => 'existing' in p ? [{key: `e${p.existing}`, src: `/api/photo/${r?.id}/${p.existing}`}]
            : 'data' in p ? [{key: p.token ?? `d${i}`, src: p.data}] : [])}/>
        {id && !mbId ? <div id="ta-hints" className="suggestions">
          {hints.label ? <small>{hints.label}</small> : null}
          {hints.items.map(h => (
            <button key={h.id} type="button" className="quiet" onClick={() => applyHint(h.id)}>{h.text}</button>
          ))}
        </div> : null}
        {id && !mbId && dupHint ? <p className="dup-hint">{dupHint}</p> : null}
        <Collapse open={!!id || releaseSettled(info)} className="collapse-overflow"><h3 className="section-title form-group-title">这一张</h3>
          <CopyCard ctx={ctx} lookup={lookup} editing={!!id} credits={showCredits} creditsInFix={creditsInFix} onTitle={onTitleInput} onArtist={onArtistInput}/></Collapse>
        {/* 编辑已有专辑时不含买入信息：钱的部分在「管理」里编辑（PurchaseForm） */}
        {batch ? <>
          <h3 className="section-title form-group-title">该张单价（{v.currency}）</h3>
          <div className="row-group"><MoneyRow label="买入金额" id="f-price" name="price" min="0" integer={v.currency === 'JPY'}
            value={v.price} zeroOnEmpty={false} onValue={price => set({price})}/></div>
          <p className="row-note">整单优惠、运费与额外费用将在批量采购页统一分摊。</p>
        </> : !id && (modules.acquisition || modules.circulation) ? <>
          <h3 className="section-title form-group-title">购买信息</h3>
          <div className="row-group">
            {modules.acquisition ? <MoneySection ctx={ctx} preview={preview} shipItem={shipItem}/> : null}
            {modules.acquisition ? <ShopField value={v.location} records={app.state.records}
                       defaultShop={prefs.get('location', '')}
                       onChange={val => { set({location: val}); dirty(); }}/> : null}
            {!id && modules.circulation ? <div className="row" id="record-status">
              <label>入库位置</label>
              <div className="row-value">
                <Seg ariaLabel="入库位置"
                     options={[{value: 'overseas', label: '海外库存'}, {value: 'domestic', label: '国内库存'}]}
                     value={v.status || ''} onValue={s => { set({status: s as Status}); dirty(); }}/>
              </div>
            </div> : null}
          </div>
        </> : null}
        <h3 className="section-title form-group-title">备注</h3>
        <div className="form-grid record-remarks">
          <TextareaField label="备注 · 这张副本" name="note" value={v.note}
            onChange={val => {set({note: val}); dirty();}}/>
          <TextareaField label="备注 · 这张专辑（所有副本共享）" name="noteAlbum" value={v.noteAlbum}
            onChange={val => {set({noteAlbum: val}); dirty();}}/>
        </div>
      </div>
      <div className="drawer-footer">
        <NeedChips id="record-needs" items={needs} onPick={goTo}/>
        <FormMessage error={error}/>
        <button type="button" onClick={() => batch ? batch.cancel() : app.backDrawer()}>取消</button>
        <button type="submit" className={'primary record-save' + (needs.length ? ' is-waiting' : '')} aria-busy={saving || collectBusy}
          aria-describedby={needs.length ? 'record-needs' : undefined} disabled={saving || collectBusy || (!edited && !batch)}>
          {saving || collectBusy ? photos.uploading ? '上传照片中…' : '正在保存…' : id ? '保存修改' : batch ? '加入本批' : '保存并入库'}</button>
      </div>
    </form>
  );
}
