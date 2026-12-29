// 发行资料页（详情的二级页）：这张专辑的全部发行信息，分「身份」「规格」「曲目」三块；空字段整行隐藏，编号 / 条码 / 刻码可复制。
import {useApp} from '../../state/AppContext';
import type {AppCtx} from '../../state/AppContext';
import {formatPackagingName} from '../../core/album-packaging';
import {PackagingLabel} from '../../components/PackagingIcon';
import {dedupeCatalog, displayCopyRegion, UNKNOWN_REGION} from '../../core/release-metadata';
import {Tracklist} from '../../components/Tracklist';
import {undeterminedRegion} from '../../core/release-group';
import {BarcodeIco, DiscIco} from '../../components/icons';
import {DetailSection} from './DetailSection';
import {Rows, type Row} from './Rows';
import {boundSource, isDigitalReference, sourceName, sourceUrl} from '../../core/release-source';
import {regionCode, regionOption} from '../../core/regions';
import {releasePending} from '../../core/lookup';
import {queueConfirm} from '../../core/lookup-handoff';
import {releaseDateText} from '../../core/release-fields';

export function openReleasePage(app: AppCtx, id: string) {
  app.openDrawer({title: '发行资料', content: <ReleaseBody id={id}/>,
    // 返回 = 弹栈露出下面那一层详情（它一直挂载着），不是重新打开一个新详情页：不会重新加载
    back: {label: '返回专辑详情', run: () => { app.backDrawer(); }}});
}

function ReleaseBody({id}: {id: string}) {
  const app = useApp();
  const r = app.rec(id);
  if (!r) return null;
  const info = r.releaseInfo ?? {};
  const reference = isDigitalReference(info);
  const catalogCountry = reference ? '' : regionCode(info.country);
  const code = info.countryOverride || catalogCountry;
  const conflict = !!(info.countryOverride && catalogCountry && code !== catalogCountry && code !== 'XU');
  const source = boundSource(info) ? {name: sourceName(info), url: sourceUrl(info)} : null;
  const pkg = info.packaging || formatPackagingName(r.version, r.packaging);
  const catalog = reference ? '' : dedupeCatalog(info.catalogNumber);
  const specs: Row[] = [
    pkg && {label: '包装', value: pkg === '待核对' ? '包装待核对' : <PackagingLabel text={pkg}/>},
    info.edition && {label: '版次', value: info.edition},
    info.format && {label: '介质', value: info.format},
    !reference && info.discCount && {label: '碟数', value: info.discCount},
    info.matrix && {label: '内圈刻码', value: info.matrix, copy: info.matrix},
    info.extras && {label: '附件与特典', value: info.extras},
    info.observations && {label: '照片可见情况', value: info.observations},
  ];
  return <div className="detail-page">
    <DetailSection icon={BarcodeIco} title="身份"><Rows rows={[
      info.unofficial === '1' && {label: '来源', value: '非官方发行（私版）· 无资料库条目'},
      source && {label: reference ? '数字参考' : '来源', value: <a href={source.url} target="_blank" rel="noopener noreferrer">{source.name} ↗</a>},
      reference && releasePending(r) && {label: '实体版本', value: <button type="button" className="quiet" onClick={() => {
        queueConfirm(id); app.closeDrawerAndGo('#lookup');
      }}>待核对 · 去查询</button>},
      {label: info.countryOverride ? '地区（手动补录）' : '地区', value: code ? regionOption(code)
        : undeterminedRegion(info) || displayCopyRegion(info, r.pressing) || UNKNOWN_REGION},
      conflict && {label: '资料库地区', value: regionOption(catalogCountry)},
      !!info.country && !catalogCountry && {label: '历史地区（未核对）', value: info.country},
      !reference && info.releaseDate && {label: '发行日期', value: releaseDateText(info.releaseDate)},
      !reference && info.label && {label: '厂牌', value: info.label},
      catalog && {label: '唱片编号', value: catalog, copy: info.catalogNumber},
      info.barcode && {label: info.barcodeConfirmedByUser === '1' ? '条码（用户确认）' : '条码', value: info.barcode, copy: info.barcode},
    ]}/></DetailSection>
    {specs.some(Boolean) ? <DetailSection icon={DiscIco} title="规格"><Rows rows={specs}/></DetailSection> : null}
    {r.releaseInfo ? <Tracklist releaseInfo={r.releaseInfo} reference={reference}/> : null}
  </div>;
}
