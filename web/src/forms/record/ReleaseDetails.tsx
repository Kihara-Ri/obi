// 「这一张」里的专辑名 / 艺人行、实物包装行，以及版本卡「更正资料」里展开的内容。
import {useMemo, useState, type ReactNode} from 'react';
import {useLedger} from '../../state/AppContext';
import {ReleaseMetadataFields} from '../../components/ReleaseMetadataFields';
import {PackagingPicker} from '../../components/PackagingIcon';
import {CopyField} from '../../components/CopyField/CopyField';
import {Collapse} from '../../components/ui/Collapse';
import {FocusField} from '../FocusField';
import {PACKAGING_PRESETS, packagingDisplay} from '../../core/album-packaging';
import {reviewedPackaging} from '../../core/record-requirements';
import {recordMedium} from '../../core/medium';
import {formatSize, VINYL_SPEEDS} from '../../core/vinyl';
import {VinylFields} from './VinylFields';
import {copyPressing} from '../../core/release-metadata';
import {isDigitalReference} from '../../core/release-source';
import type {ReleaseInfo} from '../../types';
import type {FormCtx} from './context';

interface Credits {ctx: FormCtx; onTitle: (value: string) => void; onArtist: (value: string) => void}
// 已绑定资料库版本时改名不再触发「按名字找封面 / 提示」，只记下更正
function useTitle({ctx, onTitle}: Credits) {
  const {v, set, dirty} = ctx;
  return (title: string) => {
    if (!v.releaseInfo.musicBrainzReleaseId && !v.releaseInfo.ndlBibId) { onTitle(title); return; }
    set({title}); dirty();
  };
}

/** 「这一张」里的专辑名、艺人：行内输入（手动录入、只有书目资料的版本、缺名字时）。 */
export function RecordCredits({show, ...credits}: Credits & {show: boolean}) {
  const {v} = credits.ctx;
  const changeTitle = useTitle(credits);
  return <Collapse id="record-credits" open={show}>
    <CopyField inline label="专辑名" labelFor="f-title"><input type="text" id="f-title" name="title" required autoComplete="off"
      placeholder="必填" value={v.title} onChange={e => changeTitle(e.target.value)}/></CopyField>
    <CopyField inline label="艺人" labelFor="f-artist"><input type="text" id="f-artist" name="artist" required autoComplete="off"
      placeholder="必填" value={v.artist} onChange={e => credits.onArtist(e.target.value)}/></CopyField>
  </Collapse>;
}

/** 库里用过的厂牌，用得多的在前，给「厂牌」下拉做建议 */
function useLabels() {
  const records = useLedger().state.records;
  return useMemo(() => {
    const count = new Map<string, number>();
    for (const r of records) { const l = r.releaseInfo?.label?.trim(); if (l) count.set(l, (count.get(l) || 0) + 1); }
    return [...count].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).map(([l]) => l);
  }, [records]);
}

/** 版本卡「更正资料」展开的内容：编辑已绑定的专辑时含专辑名 / 艺人，加上发行资料各项（极少用）。 */
export function ReleaseFix({credits, extra, ...c}: Credits & {credits: boolean; extra?: ReactNode}) {
  const {v, set, dirty} = c.ctx;
  const changeTitle = useTitle(c);
  const labels = useLabels();
  const omit: (keyof ReleaseInfo)[] = ['barcode', 'catalogNumber', 'packaging'];
  if (isDigitalReference(v.releaseInfo)) omit.push('label', 'releaseDate', 'discCount');
  return <div className="release-fix">
    {credits ? <div className="form-grid release-fix-credits">
      <FocusField label="专辑名" name="title" required value={v.title} onValue={changeTitle}/>
      <FocusField label="艺人" name="artist" required value={v.artist} onValue={c.onArtist}/>
    </div> : null}
    <ReleaseMetadataFields info={v.releaseInfo} omit={omit} labels={labels}
      onChange={(key, value) => {
      const next = {...v.releaseInfo, [key]: value};
      set({releaseInfo: next,
        ...(key === 'countryOverride' ? {pressing: copyPressing(next)} : {})});
      dirty();
    }}/>
    {extra}
  </div>;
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
    // 选了预设就收起；「其他」在打字，保持展开（受控，名字由空变非空也不换树、不失焦）
    setExpanded(!preset);
    dirty();
  }}/>;
  const spec = v.vinyl ?? {};
  const size = spec.size || formatSize(v.releaseInfo);
  const vinylValue = [size && size + '″', VINYL_SPEEDS.find(x => x.value === spec.speed)?.label, spec.mediaGrade].filter(Boolean).join(' · ');
  return <>
    <CopyField id="record-packaging" className="record-package-review" label="实物包装" value={name ? packagingDisplay(name).name : ''}
      open={!name || expanded} onOpenChange={setExpanded}>{picker}</CopyField>
    {vinyl ? <CopyField label="黑胶规格与品相" hint="尺寸、转速、彩胶、品相" value={vinylValue} empty="选填">
      <VinylFields ctx={ctx}/></CopyField> : null}
  </>;
}
