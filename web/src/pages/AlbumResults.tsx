// 查询页的文字搜索结果：先按专辑列出，点开再看所选介质的版本卡片。
// 库里已有的专辑排在最前并标出；版本日本版 / 有条码的在前，其余折叠。
// 展开 / 收起整张详情、按钮 → 读取中 → 版本列表、「还有 N 个版本」都走 Collapse（容器变化有动画）。
import type {LookupMedium} from '../core/medium';
import {useEffect, useState} from 'react';
import {useApp} from '../state/AppContext';
import {api} from '../core/api';
import {normalizeCatno, ownedAlbums} from '../core/lookup';
import {statusName} from '../core/modules';
import {openDetail} from '../forms/DetailDrawer';
import type {AlbumRecord, ReleaseCandidate, ReleaseInfo} from '../types';
import {coverReveal} from '../core/cover-reveal';
import {LookupCard} from './LookupCard';
import {Collapse} from '../components/ui/Collapse';
import {useLatched} from '../hooks/useLatched';
import {ReserveAlbumDetail} from '../forms/ReserveAlbumDetail';
import '../pages/ReservationsPage.css';
import {SourceTags} from '../components/ReleaseCandidateCard/ReleaseSummary';
import {SOURCE_LABEL, type ReleaseSource} from '../core/release-source';

export interface AlbumHit {id: string; title: string; artist: string; year: string; kind: string; source: string; cover: string; coverSource?: 'itunes' | 'caa' | ''}
const KIND: Record<string, string> = {album: '专辑', ep: 'EP', single: '单曲', other: ''};
const SHOWN = 5;
// 本次运行里已经显现过的专辑封面：折叠 / 重新渲染后直接显示，不重播
const revealed = new Set<string>();
function reveal(img: HTMLImageElement) {
  if (!revealed.has(img.src)) {revealed.add(img.src); coverReveal(img);}
  img.style.opacity = '1';
}

function Album({hit, owned, confirming, medium, onAdd}: {hit: AlbumHit; owned: AlbumRecord[]; confirming: boolean; medium: LookupMedium; onAdd: (c: ReleaseCandidate, info: ReleaseInfo) => void}) {
  const app = useApp();
  const [open, setOpen] = useState(false);
  const [opened, setOpened] = useState(false);   // 第一次展开才挂载详情（才去读简介），之后收起保持挂载，Collapse 带内容收起
  const [more, setMore] = useState(false);
  const [versions, setVersions] = useState<ReleaseCandidate[] | null>(null);
  const [listing, setListing] = useState(confirming);   // 先看专辑简介；为库里那张确认版本时直接列版本
  const [error, setError] = useState('');
  const [src, setSrc] = useState(hit.cover);
  const [shown, setShown] = useState(false);
  const caa = hit.source === 'musicbrainz' ? `https://coverartarchive.org/release-group/${hit.id}/front-250` : '';
  // 封面加载失败 / 8 秒没出来：iTunes 的退回 CAA，CAA 的就放弃（显示占位）
  const fail = () => setSrc(s => s && s !== caa && caa ? caa : '');
  useEffect(() => {
    if (!src || shown) return;
    const t = setTimeout(fail, 8000);
    return () => clearTimeout(t);
  }, [src, shown]);   // eslint-disable-line react-hooks/exhaustive-deps
  const label = src && src === hit.cover && hit.coverSource === 'itunes' ? 'iTunes' : src ? 'CAA' : '';
  // 资料库繁忙时读不到版本：错误旁边给「重试」，重新读之前先清掉旧错误
  const load = () => {
    setError('');
    api<{candidates: ReleaseCandidate[]}>('catalog/versions', {id: hit.id, title: hit.title, artist: hit.artist, medium})
      .then(r => setVersions(r.candidates)).catch(err => setError(err instanceof Error ? err.message : String(err)));
  };
  const toggle = () => { setOpen(!open); setOpened(true); if (!open && listing && !versions) load(); };
  const showVersions = () => { setListing(true); if (!versions) load(); };
  const note = owned.length ? `已有 ${owned.length} 张（${owned.map(r => statusName(r.status, app.modules)).join('、')}）` : '还没有';
  // 库里这张的唱片编号（没有条码的旧记录靠它认）：对上的版本打标并排最前
  const mine = new Set(owned.flatMap(r => (r.releaseInfo?.catalogNumber || '').split(' / ').map(normalizeCatno)).filter(Boolean));
  const isMine = (c: ReleaseCandidate) => (c.releaseInfo.catalogNumber || '').split(' / ').some(n => mine.has(normalizeCatno(n)));
  const ordered = versions ? [...versions].sort((a, b) => Number(isMine(b)) - Number(isMine(a))) : [];
  const card = (c: ReleaseCandidate) => <LookupCard key={c.id} c={c} owned={note} tag={isMine(c) ? '库里这张' : undefined} fallbackArt={src}
    medium={medium} confirming={confirming} onAdd={info => onAdd(c, info)}/>;
  const shownError = useLatched(error, !!error);
  return <li className="album-hit">
    <div className="ah-row">
      <button type="button" className="ah-main" aria-expanded={open} onClick={toggle}>
        <span className="ah-art">{src ? <img key={src} src={src} alt="" loading="lazy" style={{opacity: 0}} onLoad={e => {setShown(true); reveal(e.currentTarget);}} onError={fail}/> : <span className="ah-none" aria-hidden="true">♪</span>}
          {src && shown && label ? <i className="cover-origin" title={`封面来源：${label}`}>{label}</i> : null}</span>
        <span className="ll-text"><strong>{hit.title}</strong><span>{hit.artist}</span>
          <span>{[hit.year, KIND[hit.kind]].filter(Boolean).join(' · ')}</span>
          <SourceTags names={[SOURCE_LABEL[hit.source as ReleaseSource] ?? hit.source]}/></span>
      </button>
      {owned.length ? <button type="button" className="ah-owned" onClick={() => openDetail(app, owned[0].id)}>库里已有</button> : null}
    </div>
    <Collapse open={open}>{opened ? <div className="ah-versions">
      {!confirming && (hit.source === 'musicbrainz' || hit.source === 'discogs') ? <ReserveAlbumDetail
        pick={{title: hit.title, artist: hit.artist, albumId: hit.id, source: hit.source, year: hit.year, cover: ''}}/> : null}
      <Collapse open={!listing}><button type="button" className="ah-list" onClick={showVersions}>看版本、以此入库</button></Collapse>
      <Collapse open={listing && !!error}><p className="lookup-msg is-error ah-retry" role="alert"><span>{shownError}</span>
        <button type="button" className="quiet" onClick={load}>重试</button></p></Collapse>
      <Collapse open={listing && !versions && !error}><p className="lookup-msg" role="status">读取版本中…</p></Collapse>
      <Collapse open={!!versions && !versions.length}><p className="lookup-msg">没有找到匹配的版本</p></Collapse>
      <Collapse open={!!versions?.length}>
        <ul>{ordered.slice(0, SHOWN).map(card)}</ul>
        <Collapse open={more}>{more ? <ul className="ah-more">{ordered.slice(SHOWN).map(card)}</ul> : null}</Collapse>
        <Collapse open={!more && ordered.length > SHOWN}><p className="ah-more-toggle">
          <button type="button" className="quiet" onClick={() => setMore(true)}>还有 {ordered.length - SHOWN} 个版本</button></p></Collapse>
      </Collapse>
    </div> : null}</Collapse>
  </li>;
}

export function AlbumResults({albums, records, confirming, medium, onAdd}: {
  albums: AlbumHit[]; medium: LookupMedium; records: AlbumRecord[]; confirming: boolean; onAdd: (c: ReleaseCandidate, info: ReleaseInfo) => void;
}) {
  const rows = albums.map(hit => ({hit, owned: ownedAlbums(records, hit.title, hit.artist)}))
    .sort((a, b) => Number(!!b.owned.length) - Number(!!a.owned.length));
  return <ul>{rows.map(({hit, owned}) => <Album key={hit.id + ':' + medium} hit={hit} owned={owned} confirming={confirming} medium={medium} onAdd={onAdd}/>)}</ul>;
}
