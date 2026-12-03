// 发行资料与实物包装分开：缺包装时直接展示必选图标，已知包装可就地更换。
import {useState} from 'react';
import {ReleaseMetadataFields} from '../../components/ReleaseMetadataFields';
import {PackagingPicker} from '../../components/PackagingIcon';
import {Details} from '../../components/ui/Details';
import {Collapse} from '../../components/ui/Collapse';
import {FocusField} from '../FocusField';
import {PACKAGING_PRESETS, confirmedPackagingName, packagingDisplay, packagingKind} from '../../core/album-packaging';
import {recordMedium} from '../../core/medium';
import {VINYL_PACKAGING} from '../../core/vinyl';
import {VinylFields} from './VinylFields';
import {copyPressing} from '../../core/release-metadata';
import {isDigitalReference} from '../../core/release-source';
import type {ReleaseInfo} from '../../types';
import type {FormCtx, RecordValues} from './context';

export function RecordCredits({ctx, show, editing, onTitle, onArtist}: {
  ctx: FormCtx; show: boolean; editing: boolean; onTitle: (value: string) => void; onArtist: (value: string) => void;
}) {
  const {v, set, dirty} = ctx;
  const changeTitle = (title: string) => {
    if (!v.releaseInfo.musicBrainzReleaseId && !v.releaseInfo.ndlBibId) { onTitle(title); return; }
    set({title}); dirty();
  };
  return <Collapse id="record-credits" open={show}><div className="form-grid form-section">
    <FocusField label={editing ? '专辑名（更正用）' : '专辑名'} name="title" required value={v.title} onValue={changeTitle}/>
    <FocusField label="艺人" name="artist" required value={v.artist} onValue={onArtist}/>
  </div></Collapse>;
}

export function ReleaseDetails({ctx, show, onUnofficial}: {ctx: FormCtx; show: boolean; onUnofficial: (on: boolean) => void}) {
  const {v, set, dirty} = ctx;
  const omit: (keyof ReleaseInfo)[] = ['barcode', 'catalogNumber', 'packaging'];
  if (isDigitalReference(v.releaseInfo)) omit.push('label', 'releaseDate', 'discCount');
  return <Collapse open={show}><ReleaseMetadataFields info={v.releaseInfo} oldPressing={v.pressing}
      omit={omit} onUnofficial={onUnofficial}
      onChange={(key, value) => {
      const next = {...v.releaseInfo, [key]: value};
      set({releaseInfo: next,
        ...(key === 'countryOverride' ? {pressing: copyPressing(next)} : {})});
      dirty();
    }}/></Collapse>;
}

/** 资料库缺包装与旧记录待核对都走同一必选入口，不从照片或数字发行推断。 */
export function PackageReview({ctx}: {ctx: FormCtx}) {
  const {v, set, dirty} = ctx;
  const [expanded, setExpanded] = useState(false);
  const name = reviewedPackaging(v);
  const vinyl = recordMedium(v.releaseInfo) === 'vinyl';
  const picker = <PackagingPicker required vinyl={vinyl} value={name} onPick={label => {
    // 黑胶预设和「其他」一样不带 3D 结构（D-055）
    const preset = PACKAGING_PRESETS.find(p => p.label === label);
    const text = label.trim();
    if (!preset && !text) return;
    // 「其他」不带结构：去掉旧预设的结构字段，保留照片映射，3D 保持 2D。
    const {structure, thickness, panels, pockets, pocketOpening, holder, tray, discs, miniLP, slipcase, size, ...keep} = v.packaging ?? {};
    set({version: preset ? preset.label : label, packaging: preset ? {...v.packaging, ...preset.spec} : keep,
      releaseInfo: {...v.releaseInfo, packaging: preset ? preset.label : label}});
    setExpanded(true);
    dirty();
  }}/>;
  return <><section id="record-packaging" className="form-section field record-package-review" data-error-anchor tabIndex={-1}>
    {/* 始终同一棵树：自由描述输入时 name 由空变非空，不能换分支，否则输入框失焦 */}
    <Details summary={name ? <>实物包装 · {packagingDisplay(name).name}</> : <span className="field-label">请选择实物包装 · 必选</span>}
      open={!name || expanded} onOpenChange={setExpanded}>
      {picker}
    </Details>
  </section>{vinyl ? <VinylFields ctx={ctx}/> : null}</>;
}

/** 已确认的包装名；黑胶副本上残留的 CD 预设（3D 结构不适用）不算，要重选（D-055） */
export function reviewedPackaging(v: RecordValues): string {
  const name = confirmedPackagingName(v.version, v.packaging, v.releaseInfo.packaging);
  if (recordMedium(v.releaseInfo) !== 'vinyl') return name;
  const kind = packagingKind(name);
  return kind === 'other' || VINYL_PACKAGING.some(p => p.value === kind) ? name : '';
}
