// 手动补录发行资料。地区只从目录允许的选项中选择。
import type {ReleaseInfo} from '../types';
import {displayCopyRegion} from '../core/release-metadata';
import {isDigitalReference} from '../core/release-source';
import {regionCode, regionOption, REGION_OPTIONS} from '../core/regions';
import './ReleaseMetadataFields.css';
import {Details} from './ui/Details';
import {PackagingPicker} from './PackagingIcon';
import {Collapse} from './ui/Collapse';
import {Dropdown} from './ui/Dropdown';

const fields: {key: keyof ReleaseInfo; label: string; hint?: string; short?: boolean}[] = [
  {key: 'catalogNumber', label: '唱片编号'}, {key: 'barcode', label: '条码'},
  {key: 'packaging', label: '包装'}, {key: 'edition', label: '版次 / 版本说明'},
  {key: 'countryOverride', label: '发行地区'},
  {key: 'releaseDate', label: '发行日期', short: true}, {key: 'label', label: '厂牌'},
  {key: 'format', label: '介质', short: true}, {key: 'discCount', label: '碟数', short: true},
  {key: 'matrix', label: '内圈刻码'},
];
// omit：已在上方检索区编辑的字段（条码、唱片编号）不在这里重复出现。
export function ReleaseMetadataFields({info, oldPressing, omit = [], onChange, onUnofficial, packagingFallback = ''}: {
  info: ReleaseInfo; oldPressing?: string; omit?: (keyof ReleaseInfo)[];
  /** 发行资料没写包装时，选择卡按副本已有的包装名预选。 */
  packagingFallback?: string;
  /** 提供时在最上面显示「非官方发行」开关（私版没有资料库条目，按手动录入处理）。 */
  onUnofficial?: (on: boolean) => void;
  onChange: (key: keyof ReleaseInfo, value: string) => void;
}) {
  const catalogCountry = isDigitalReference(info) ? '' : regionCode(info.country);
  const override = regionCode(info.countryOverride);
  const conflict = !!(catalogCountry && override && override !== 'XU' && catalogCountry !== override);
  const region = displayCopyRegion(info, oldPressing);
  return <Details className="adv record-release-fields" summary={<span className="rmf-summary">手动更正发行资料（极少用）
      {region ? <span className="rmf-summary-region" key={region}>{' · ' + region}</span> : ''}
      {info.unofficial === '1' ? ' · 非官方' : ''}</span>}>
    {onUnofficial ? <label className="rmf-unofficial">
      <input type="checkbox" checked={info.unofficial === '1'} onChange={e => onUnofficial(e.target.checked)}/>
      <span><b>非官方发行（私版 / Bootleg）</b><small>资料库里没有条目；按手动录入处理，不核对资料库、不生成 3D</small></span>
    </label> : null}
    <div className="form-grid rmf-grid">
      {fields.filter(f => !omit.includes(f.key)).map(({key, label, hint, short}) => <div className={'field' + (short ? '' : ' full')} key={key}>
        {key === 'packaging' ? <>
          <span className="rmf-label">{label}</span>
          <PackagingPicker value={info.packaging || packagingFallback} onPick={text => onChange(key, text)}/>
        </> : key === 'countryOverride' ? <>
          <span className="rmf-label">{label}</span>
          <Dropdown className="rmf-region" label={label} value={override}
            options={REGION_OPTIONS} onPick={code => onChange(key, code)}/>
          <Collapse open={!!override}><small>手动补录</small>
            <Collapse open={conflict}><small>资料库地区 {catalogCountry ? regionOption(catalogCountry) : ''}</small></Collapse>
          </Collapse>
        </> : <>
          <label htmlFor={'release-' + key}>{label}</label>
          <input id={'release-' + key} type="text" value={(info[key] as string) || ''}
            onChange={e => onChange(key, e.target.value)} title={hint}/>
        </>}
      </div>)}
    </div>
  </Details>;
}
