// 添加 / 编辑专辑表单：先以条码 / 唱片编号确定发行版（查不到可手动录入未收录版本），
// 封面自动抓取（唯一精确匹配自动带入）、日元成本实时折算、库内模糊匹配带入、
// 实物照片（HEIC 压缩）、碟盒/版次/侧标联动。各区块与逻辑拆在 forms/record/。
import {useEffect, useRef, useState} from 'react';
import {api} from '../core/api';
import type {RecordMetadataSave} from '../core/record-metadata';
import {today} from '../core/format';
import {copyPressing} from '../core/release-metadata';
import {isDigitalReference} from '../core/release-source';
import {prefs} from '../core/prefs';
import {useApp} from '../state/AppContext';
import type {AppCtx} from '../state/AppContext';
import type {AlbumRecord, Currency, ReleaseCandidate, Status} from '../types';
import {CopyEditionFields} from '../components/CopyEditionFields';
import {Collapse} from '../components/ui/Collapse';
import {Seg} from '../components/ui/Seg';
import {ShopField} from '../components/ShopField';
import {TextareaField} from './fields';
import {usePhotoSlots} from './PhotoSlots';
import {useFormSubmit} from './shared';
import {FormMessage, useFormFeedback} from './form-feedback';
import {buildMetadataPayload, buildPayload} from './record/buildPayload';
import {initialValues, seedFields, type FormCtx, type RecordValues} from './record/context';
import {applyCover} from './record/pickRelease';
import {matchReleaseCover} from './record/releaseCover';
import {originOf} from '../core/version-cover';
import {MoneySection} from './record/MoneySection';
import {PhotoEntry} from './record/PhotoEntry';
import {PackageReview, RecordCredits, ReleaseDetails, reviewedPackaging} from './record/ReleaseDetails';
import {ReleaseLookupSection} from './record/ReleaseLookupSection';
import {useCostPreview} from './record/useCostPreview';
import {ME} from '../core/reservations';
import {afterRecordCreated, ReserveBanner, useReservePrefill, type ReserveTarget} from './record/ReserveLink';
import {useCoverSearch} from './record/useCoverSearch';
import {useRecordHints} from './record/useRecordHints';
import {useReleaseLookup} from './record/useReleaseLookup';

/** seed：从「查询」页带入已核对的发行版；reserve：从预定页「找到了」打开，保存后记为已找到。 */
export function openRecordForm(app: AppCtx, id?: string, seed?: ReleaseCandidate, reserve?: ReserveTarget) {
  app.openDrawer({title: id ? '编辑专辑' : reserve ? '找到了 · 添加专辑' : '添加专辑', asForm: true, content: <RecordForm id={id} seed={seed} reserve={reserve}/>});
}

export function RecordForm({id, seed, reserve}: {id?: string; seed?: ReleaseCandidate; reserve?: ReserveTarget}) {
  const app = useApp();
  const {modules} = app;
  const r = id ? app.rec(id) : undefined;
  const {error, saving, run, setError} = useFormSubmit();
  const feedback = useFormFeedback();
  const formRef = useRef<HTMLFormElement>(null);
  const base = useRef<Partial<AlbumRecord>>(r ? {...r} : {
    title: '', artist: '', price: '', date: modules.acquisition ? today() : '',
    currency: (prefs.get('currency', modules.circulation ? 'JPY' : 'CNY') as Currency) || 'CNY',
    location: modules.acquisition ? prefs.get('location', '') : '', fees: '0', actual: '', note: '',
    ...(seed ? seedFields(seed) : {}),
  });
  const where: Status | null = r ? null : !modules.circulation ? 'domestic' : (base.current.currency === 'CNY' ? 'domestic' : 'overseas');
  const [v, setV] = useState<RecordValues>(() => initialValues(base.current, where));
  const live = useRef(v); live.current = v;
  const dirty = () => app.setDrawerDirty(true);
  const ctx: FormCtx = {v, setV, live, base, dirty, formRef,
    set: patch => setV(prev => ({...prev, ...patch}))};
  const {set} = ctx;
  const cover = useCoverSearch(ctx, !!r?.cover);
  const lookup = useReleaseLookup(ctx, cover, r);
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
  // 该副本若在日元运单里分摊过运费，费用字段下注明日元原额与折算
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
  useEffect(() => { app.setDrawerDirty(edited); }, [edited]);
  const {manualRelease, identified} = lookup;
  const mbId = v.releaseInfo.musicBrainzReleaseId;
  const showCredits = !!(id || manualRelease || lookup.pendingRelease || v.releaseInfo.ndlBibId || isDigitalReference(v.releaseInfo));
  useReservePrefill(ctx, showCredits, reserve);
  // 侧标只属于日版：确认是日版才出现且必填；其它版本不出现，保存时沿用打开时的原值（新增为空），不改历史数据
  const japan = (identified || !!id) && copyPressing(v.releaseInfo, v.pressing) === '日版';
  useEffect(() => {
    const control = feedback.issue?.control;
    if (!control) return;
    if ((control.id === 'f-title' && v.title.trim()) || (control.id === 'f-artist' && v.artist.trim())
        || (control.closest('#record-packaging') && reviewedPackaging(v))
        || (control.closest('.lookup-head') && !lookup.needsMedium)
        || (control.closest('.record-copy-edition') && (!japan || v.obi === '带侧标' || v.obi === '无侧标'))
        || (control.id === 'record-lookup' && identified && lookup.verification === 'verified'
        && lookup.barcode === (v.releaseInfo.barcode || ''))) feedback.clear();
  }, [v, japan, identified, lookup.verification, lookup.barcode, feedback.issue]);
  useEffect(() => {
    if ((error === '正在检索发行资料，请稍候' && !lookup.busy)
        || (error.startsWith('封面还在匹配中') && !cover.busy)
        || (error === '还有照片在处理中，等缩略图就绪后再保存' && !photos.hasPending)) setError('');
  }, [error, lookup.busy, cover.busy, photos.hasPending]);
  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    feedback.clear(); setError('');
    const fieldError = (selector: string, message: string) => {
      const field = formRef.current?.querySelector<HTMLElement>(selector);
      if (field) feedback.show(field, message); else setError(message);
    };
    const miss = ([['title', '专辑名'], ['artist', '艺人']] as const).filter(([k]) => !v[k].trim());
    if (miss.length) { fieldError(showCredits ? `#f-${miss[0][0]}` : '#record-lookup', showCredits ? `请填写${miss[0][1]}` : '请先通过条码或唱片编号匹配发行版'); return; }
    if (!id && !identified) {fieldError('#record-lookup', '请先确认发行版本；资料库都查不到时可选择手动录入');return;}
    if (lookup.needsMedium) {fieldError('.lookup-head [role="group"]', '请选择实物介质');return;}
    if (lookup.verification !== 'verified' || lookup.barcode !== (v.releaseInfo.barcode || '')) {
      fieldError('#record-lookup', '条码尚未通过资料库校验，请确认对应发行版本后保存');return;
    }
    if (lookup.busy) {setError('正在检索发行资料，请稍候');return;}
    if (!reviewedPackaging(v)) {
      fieldError('#record-packaging [role="radiogroup"]', '请选择这张专辑的实物包装后保存');
      return;
    }
    if (japan && v.obi !== '带侧标' && v.obi !== '无侧标') { fieldError('.record-copy-edition [role="group"]', '日版请选择这张副本是带侧标还是无侧标'); return; }
    if (cover.busy) {setError('封面还在匹配中（通常约 10 秒），稍候再保存；也可以之后在编辑里补封面');return;}
    if (photos.hasPending) { setError('还有照片在处理中，等缩略图就绪后再保存'); return; }
    let prompt: (() => void) | null = null;   // 新专辑对上某条待找的预定：保存流程结束后弹出提示
    void run(app, async () => {
      const readyPhotos = await photos.prepare();
      const values = japan ? v : {...v, obi: base.current.obi || ''};
      if (id) app.applyRecordMetadata(await api<RecordMetadataSave>('records/metadata',
        buildMetadataPayload(base.current, values, readyPhotos)));
      else prompt = await afterRecordCreated(app, (await api<{ids: string[]}>('records',
        buildPayload(base.current, values, where, readyPhotos, modules.acquisition))).ids?.[0], v.title, v.artist, reserve);
    }, reserve ? (reserve.personId === ME ? '已入库，记为已入手' : `已入库，记为${reserve.name}的预定`) : '已保存', {backOnSave: !!id, refresh: !id}).then(() => prompt?.());
  };
  return (
    <form id="record-form" ref={formRef} onSubmit={submit} noValidate
          data-status={where || r?.status} data-cur={v.currency}>
      <div className="drawer-body" inert={saving}>
        {feedback.feedback}
        <ReserveBanner target={reserve}/>
        <PhotoEntry ctx={ctx} photos={photos} recordId={r?.id ?? null}/>
        <h3 className="section-title form-group-title">专辑资料</h3>
        <ReleaseLookupSection canLeaveManual={!id} v={v} lookup={lookup} cover={cover} coverSrc={base.current.cover || ''} coverOrigin={originOf(base.current.coverSource)}
          photoSources={photos.slots.flatMap((p, i) => 'existing' in p ? [{key: `e${p.existing}`, src: `/api/photo/${r?.id}/${p.existing}`}]
            : 'data' in p ? [{key: p.token ?? `d${i}`, src: p.data}] : [])}/>
        {id && mbId ? <button type="button" className="quiet record-refresh-release"
          disabled={lookup.busy} onClick={() => void lookup.refreshReleaseMetadata()}>从 MusicBrainz 补全缺失发行资料</button> : null}
        <ReleaseDetails ctx={ctx} show={!!(id || identified)} onUnofficial={lookup.setUnofficial}/>
        <RecordCredits show={showCredits} editing={!!id} ctx={ctx} onTitle={onTitleInput} onArtist={onArtistInput}/>
        {id && !mbId ? <div id="ta-hints" className="suggestions">
          {hints.label ? <small>{hints.label}</small> : null}
          {hints.items.map(h => (
            <button key={h.id} type="button" className="quiet" onClick={() => applyHint(h.id)}>{h.text}</button>
          ))}
        </div> : null}
        {id && !mbId && dupHint ? <p className="dup-hint">{dupHint}</p> : null}
        <Collapse open={!!(id || identified) && !lookup.needsMedium}><h3 className="section-title form-group-title">这一张</h3><PackageReview ctx={ctx}/></Collapse>
        <Collapse open={japan} id="record-obi"><CopyEditionFields obi={v.obi} onChange={change => { set(change); dirty(); }}/></Collapse>
        {/* 编辑已有专辑时不含买入信息：钱的部分在「管理」里编辑（PurchaseForm） */}
        {!id && (modules.acquisition || modules.circulation) ? <>
          <h3 className="section-title form-group-title">购买信息</h3>
          <div className="row-group">
            {modules.acquisition ? <MoneySection ctx={ctx} preview={preview} shipItem={shipItem}/> : null}
            {modules.acquisition ? <ShopField value={v.location} records={app.state.records}
                       defaultShop={prefs.get('location', '')}
                       onChange={val => { set({location: val}); dirty(); }}/> : null}
            {!id && modules.circulation ? <div className="row">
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
        <FormMessage error={error}/>
        {!id && !identified ? <p className="footer-hint">先查询并确认发行版（或手动录入），才能保存</p> : null}
        <button type="button" onClick={() => app.backDrawer()}>取消</button>
        <button type="submit" className="primary" aria-busy={saving} disabled={saving || !edited}>
          {saving ? photos.uploading ? '上传照片中…' : '正在保存…' : id ? '保存修改' : '保存并入库'}</button>
      </div>
    </form>
  );
}
