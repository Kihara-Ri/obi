// 发行版摘要：头部（封面 + 来源角标、名称、艺人、资料来源小字）+ 关键信息网格。
// 版本卡片展开后与专辑表单里的已确认版本共用。
import type {ReactNode} from 'react';
import {dedupeCatalog, displayCopyRegion, regionName, UNKNOWN_REGION} from '../../core/release-metadata';
import {MEDIUM_LABEL, reportedMedium} from '../../core/medium';
import {undeterminedRegion} from '../../core/release-group';
import {ORIGIN_LABEL, type CoverOrigin} from '../../core/version-cover';
import {isDigitalReference, SOURCE_LABEL, sourceName, type ReleaseSource} from '../../core/release-source';
import {regionCode} from '../../core/regions';
import type {ReleaseCandidate, ReleaseInfo} from '../../types';
import {useArtExpand} from './useArtExpand';
import {releaseDateText} from '../../core/release-fields';

/** 来源显示名由 core/release-source 统一决定；这里重新导出，保持既有调用点的导入路径。 */
export {sourceName};

/** 封面右下角的来源角标（此版本 / 同专辑 / iTunes / 上传），版本卡片与表单的封面共用 */
export const OriginTag = ({origin}: {origin?: CoverOrigin | null}) =>
  origin ? <i className="cover-origin" title={'封面来源：' + ORIGIN_LABEL[origin]}>{ORIGIN_LABEL[origin]}</i> : null;

/** 资料来源小标签（库名）：主来源在前，合并进来的同一版本（alsoIn）跟在后面；查询结果的折叠卡片与专辑行共用 */
export const SourceTags = ({names}: {names: string[]}) => {
  const list = names;
  return list.length ? <span className="src-tags" title={'资料来源：' + list.join('、')}>{list.map(n => <i key={n}>{n}</i>)}</span> : null;
};

/** 头部（封面、名称、艺人，来源作为艺人下的一行小字链接）+ 关键信息网格；表单里已确认的版本直接用它。 */
export function ReleaseSummary({title, artist, info, source, url, art, origin, headless, alsoIn, copy, legacyPressing, action, onArt}: {
  title: string; artist: string; info: ReleaseInfo; source?: string; url?: string; art?: string;
  origin?: CoverOrigin | null; headless?: boolean; action?: ReactNode; onArt?: () => void; alsoIn?: ReleaseCandidate['alsoIn']; copy?: boolean; legacyPressing?: string;
}) {
  const expand = useArtExpand<HTMLElement>();
  const link = (label: string, href?: string) => href
    ? <a href={href} target="_blank" rel="noopener noreferrer">{label} ↗</a> : label;
  // 并发检索合并：同一版本在其他资料库的条目（折叠卡片没有头部，就单独一行，连同主来源）
  // 同一资料库只列一次（合并进来的重复条目不再重复列名）
  const names = new Set([source]);
  const refs = (alsoIn ?? []).filter(ref => { const n = SOURCE_LABEL[ref.source as ReleaseSource] ?? ref.source; return !names.has(n) && !!names.add(n); });
  const also = refs.length ? refs.map((ref, i) => <span key={ref.id}>{i ? ' · ' : ''}
    {link(SOURCE_LABEL[ref.source as ReleaseSource] ?? ref.source, ref.url)}</span>) : null;
  const medium = reportedMedium(info);
  const reference = isDigitalReference(info);
  const country = copy ? info.countryOverride || (reference ? '' : regionCode(info.country)) : info.country;
  const region = regionName(country) || (!reference && undeterminedRegion(info))
    || (copy ? displayCopyRegion(info, legacyPressing) || UNKNOWN_REGION : '');
  const facts: [string, string | false | undefined][] = [
    ['唱片编号', !reference && dedupeCatalog(info.catalogNumber)],
    [info.barcodeConfirmedByUser === '1' ? '条码（用户确认）' : '条码', info.barcode], ['厂牌', !copy && reference ? info.label : !reference && info.label],
    [copy && info.countryOverride ? '地区（手动补录）' : '发行地区', region],
    [reference ? '数字发行日' : '发行日', (!copy || !reference) && releaseDateText(info.releaseDate)],
    ['介质', !headless && medium ? MEDIUM_LABEL[medium] : undefined]];
  return <>
    {headless ? null : <header className={'rcc-head' + (expand.big ? ' is-big' : '')} ref={expand.head}>
      {onArt ? <button type="button" className="rcc-art-frame rcc-art-change" aria-label="换封面" onClick={onArt}>
        {art ? <img className="rcc-art" src={art} alt="封面"/> : <span className="rcc-art is-none">无封面</span>}
        <OriginTag origin={art ? origin : null}/><em aria-hidden="true">✎</em></button>
        : art ? <span className="rcc-art-frame">
          <img className="rcc-art rcc-art-zoom" ref={expand.art} src={art} alt="封面" onClick={expand.toggle}/>
          <OriginTag origin={origin}/></span> : null}
      <span className="rcc-break" aria-hidden="true"/>
      <div className="rcc-main"><strong>{title}</strong>{action}<span>{artist}</span>
        {source ? url ? <a className="rcc-source" href={url} target="_blank" rel="noopener noreferrer"
          aria-label={`在 ${source} 查看`}>{source} ↗</a> : <small className="rcc-source">{source}</small> : null}
        {also ? <small className="rcc-source rcc-also">另见 {also}</small> : null}</div>
    </header>}
    {headless && source ? <p className="rcc-also rcc-also-line">资料来源 {link(source, url)}{also ? <> · 另见 {also}</> : null}</p> : null}
    <dl className="rcc-facts">
      {facts.filter(([, v]) => v).map(([k, v]) => <div key={k}><dt>{k}</dt><dd className="num">{v}</dd></div>)}
    </dl>
  </>;
}
