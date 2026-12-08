// 已绑定资料库版本的发行资料更正（极少用）：版本卡「更正资料」展开后的一组 CopyField 行。
// 每项按类型给最合适的控件，存下的格式统一（core/release-fields）：
// 版本说明 = 标签多选 + 补充；地区 = 下拉（留空沿用资料库）；日期 = 年 / 月 / 日下拉；厂牌 = 可输入的下拉（库里用过的厂牌）；
// 介质 = 分段；碟数 = 步进；内圈刻码是刻在碟上的任意字符，只能照抄，保留文本框。
import type {ReleaseInfo} from '../types';
import {isDigitalReference} from '../core/release-source';
import {regionCode, regionOption, REGION_OPTIONS} from '../core/regions';
import {MEDIUM_FORMAT, MEDIUM_LABEL, MEDIUM_OPTIONS, mediumOf, type Medium} from '../core/medium';
import {releaseDateText} from '../core/release-fields';
import {CopyField, CopyFields} from './CopyField/CopyField';
import {DiscStepper, EditionPicker, ReleaseDatePicker} from './ReleasePickers/ReleasePickers';
import {Combobox} from './ui/Combobox';
import {Dropdown} from './ui/Dropdown';
import {Seg} from './ui/Seg';
import './ReleaseMetadataFields.css';

type Key = keyof ReleaseInfo;
// omit：已在别处编辑的字段（条码、唱片编号、包装）不在这里重复出现。
export function ReleaseMetadataFields({info, omit = [], labels = [], onChange}: {
  info: ReleaseInfo; omit?: Key[];
  /** 厂牌建议（库里已有的厂牌，常用在前） */
  labels?: string[];
  onChange: (key: Key, value: string) => void;
}) {
  const has = (key: Key) => !omit.includes(key);
  const catalogCountry = isDigitalReference(info) ? '' : regionCode(info.country);
  const override = regionCode(info.countryOverride);
  const conflict = !!(catalogCountry && override && catalogCountry !== override);
  const regionHint = conflict ? `手动补录 · 资料库是 ${regionOption(catalogCountry)}` : override ? '手动补录' : '留空沿用资料库';
  const format = info.format || '';
  const medium = mediumOf(format);
  const pickMedium = (m: string) => { if (m !== medium) onChange('format', MEDIUM_FORMAT[m as Medium]); };
  return <CopyFields label="发行资料">
    {has('edition') ? <CopyField id="release-edition-row" label="版本说明" empty="选填" value={info.edition || ''}>
      <EditionPicker id="release-edition" value={info.edition || ''} onChange={v => onChange('edition', v)}/>
    </CopyField> : null}
    {has('countryOverride') ? <CopyField inline label="发行地区" hint={regionHint}>
      <Dropdown className="rmf-region" label="发行地区" value={override} options={REGION_OPTIONS} onPick={code => onChange('countryOverride', code)}/>
    </CopyField> : null}
    {has('releaseDate') ? <CopyField id="release-date-row" label="发行日期" empty="选填" value={releaseDateText(info.releaseDate)}>
      <ReleaseDatePicker value={info.releaseDate || ''} onChange={v => onChange('releaseDate', v)}/>
    </CopyField> : null}
    {has('label') ? <CopyField id="release-label-row" label="厂牌" empty="选填" value={info.label || ''}>
      <Combobox id="release-label" className="rmf-label-box" value={info.label || ''} onChange={v => onChange('label', v)}
        options={labels.map(l => ({value: l, label: l}))} listLabel="库里用过的厂牌" placeholder="选择或输入厂牌"
        emptyHint="库里没有，直接用输入的名字"/>
    </CopyField> : null}
    {has('format') ? <CopyField id="release-format-row" label="介质" empty="选填"
      hint={format && medium && format !== MEDIUM_FORMAT[medium] ? `资料库写的是 ${format}` : undefined}
      value={medium ? MEDIUM_LABEL[medium] : ''}>
      <Seg ariaLabel="介质" value={medium || ''} options={MEDIUM_OPTIONS} onValue={pickMedium}/>
    </CopyField> : null}
    {has('discCount') ? <CopyField inline label="碟数">
      <DiscStepper value={String(info.discCount ?? '')} onChange={v => onChange('discCount', v)}/>
    </CopyField> : null}
    {has('matrix') ? <CopyField inline label="内圈刻码" hint="照碟片内圈抄写" labelFor="release-matrix">
      <input type="text" id="release-matrix" className="rmf-matrix" placeholder="选填" autoComplete="off" autoCapitalize="characters"
        spellCheck={false} value={info.matrix || ''} onChange={e => onChange('matrix', e.target.value)}/>
    </CopyField> : null}
  </CopyFields>;
}
