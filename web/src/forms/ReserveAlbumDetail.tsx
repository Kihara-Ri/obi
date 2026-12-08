// 找专辑搜索结果里一张专辑的就地详情（ReserveHit 展开时），帮你快速认识一张陌生的专辑（2026-12-08 用户：不用列那么多版本）：
// 首发 / 类型事实行 → 风格标签与评分（MusicBrainz）→ 一段维基百科简介（中文优先，四行，可展开）→ 代表版本的曲目 →
// 来源链接。版本一概不显示（2026-12-08 用户：放进委托时根本不关心版本，可能都没听说过这张），只在后台取一个代表版本读曲目。简介走 /api/catalog/about（server/album_about），版本走查询页同一个
// /api/catalog/versions（medium=auto），曲目走 /api/release-details；三者各自到达各自显示（各段在 Collapse 里展开，不跳），简介读不到只是少一段。
import {useEffect, useLayoutEffect, useRef, useState, type ReactNode} from 'react';
import {api} from '../core/api';
import {genreName} from '../core/genres';
import type {PickedAlbum} from '../core/reservations';
import type {ReleaseCandidate, ReleaseInfo} from '../types';
import {Tracklist} from '../components/Tracklist';
import {Collapse} from '../components/ui/Collapse';
import {useLatched} from '../hooks/useLatched';
import './ReserveAlbumDetail.css';

interface About {genres: string[]; rating: {value: number; votes: number} | null; intro: {text: string; lang: string; url: string} | null}
const DIGITAL = new Set(['deezer', 'itunes']);
const sourceUrl = (p: PickedAlbum) => p.source === 'musicbrainz' ? `https://musicbrainz.org/release-group/${p.albumId}`
  : `https://www.discogs.com/master/${p.albumId.replace(/\D/g, '')}`;

/** 简介默认四行，长的可展开：高度沿 max-height 平滑过渡（容器变化有动画），收起时末尾渐隐 */
function Intro({intro}: {intro: NonNullable<About['intro']>}) {
  const ref = useRef<HTMLParagraphElement>(null);
  const [open, setOpen] = useState(false);
  const [full, setFull] = useState(0);
  const [long, setLong] = useState(false);
  useLayoutEffect(() => {
    const el = ref.current;
    if (el) { setFull(el.scrollHeight); setLong(el.scrollHeight > el.clientHeight + 2); }
  }, [intro.text]);
  return <div className={`reserve-intro${open ? ' is-open' : ''}${long ? ' is-long' : ''}`}>
    <p ref={ref} lang={intro.lang === 'zh' ? 'zh-CN' : intro.lang} style={open ? {maxHeight: full} : undefined}>{intro.text}</p>
    {long ? <button type="button" className="reserve-text-button" aria-expanded={open} onClick={() => setOpen(o => !o)}>
      {open ? '收起' : '展开'}</button> : null}
  </div>;
}

export function ReserveAlbumDetail({pick, facts}: {pick: PickedAlbum; facts?: ReactNode}) {
  const [about, setAbout] = useState<About | null>(null);
  const [versions, setVersions] = useState<ReleaseCandidate[] | null>(null);
  const [tracks, setTracks] = useState<ReleaseInfo | null>(null);
  const [error, setError] = useState('');
  const [attempt, setAttempt] = useState(0);
  const loaded = useRef<ReleaseCandidate[] | null>(null);   // 重试时版本已读到就只补曲目
  useEffect(() => {
    const controller = new AbortController(), opts = {signal: controller.signal};
    api<About>('catalog/about', {source: pick.source, id: pick.albumId, title: pick.title, artist: pick.artist}, opts)
      .then(setAbout, () => undefined);   // 简介是锦上添花：失败不报错
    return () => controller.abort();
  }, [pick.source, pick.albumId, pick.title, pick.artist]);
  useEffect(() => {
    const controller = new AbortController(), opts = {signal: controller.signal};
    setError('');
    void (async () => {
      try {
        const candidates = loaded.current ?? (await api<{candidates: ReleaseCandidate[]}>('catalog/versions',
          {id: pick.albumId, title: pick.title, artist: pick.artist, medium: 'auto'}, opts)).candidates;
        loaded.current = candidates;
        setVersions(candidates);
        const lead = candidates.find(c => !DIGITAL.has(c.source ?? '')) ?? candidates[0];
        if (!lead) return;
        setTracks((await api<{releaseInfo: ReleaseInfo}>('release-details?id=' + encodeURIComponent(lead.id), undefined, opts)).releaseInfo);
      } catch (err) {
        if (!controller.signal.aborted) setError(err instanceof Error ? err.message : String(err));
      }
    })();
    return () => controller.abort();
  }, [pick.albumId, pick.title, pick.artist, attempt]);
  const tags = about ? [...new Set(about.genres.map(genreName))] : [];
  const shownError = useLatched(error, !!error);
  return <div className="reserve-detail">
    {facts ? <p className="reserve-detail-facts">{facts}</p> : null}
    <Collapse open={!!(tags.length || about?.rating)}><div className="reserve-detail-tags">
      {about?.rating ? <b className="reserve-rating" aria-label={`MusicBrainz 评分 ${about.rating.value}，${about.rating.votes} 人`}>
        ★ {about.rating.value.toFixed(1)}<small>{about.rating.votes}</small></b> : null}
      {tags.map(t => <b key={t} className="reserve-genre">{t}</b>)}
    </div></Collapse>
    <Collapse open={!!about?.intro}>{about?.intro ? <Intro intro={about.intro}/> : null}</Collapse>
    <Collapse open={!tracks && !error && versions?.length !== 0}><p className="reserve-hint" role="status">正在读取曲目…</p></Collapse>
    <Collapse open={!!tracks}>{tracks ? <div className="reserve-detail-tracks"><Tracklist releaseInfo={tracks}/></div> : null}</Collapse>
    <Collapse open={!!error}><p className="reserve-hint is-error reserve-retry" role="alert"><span>{shownError}</span>
      <button type="button" className="reserve-text-button" onClick={() => setAttempt(n => n + 1)}>重试</button></p></Collapse>
    <p className="reserve-detail-links">
      <a href={sourceUrl(pick)} target="_blank" rel="noreferrer">{pick.source === 'musicbrainz' ? 'MusicBrainz' : 'Discogs'}</a>
      {about?.intro ? <a href={about.intro.url} target="_blank" rel="noreferrer">维基百科</a> : null}
    </p>
  </div>;
}
