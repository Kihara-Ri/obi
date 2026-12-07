// 找专辑搜索结果里一张专辑的就地详情（ReserveHit 展开时）：首发 / 类型等事实行，资料库里有几个版本（按 CD / 黑胶 / 其他计数，
// 列前几个：地区 · 日期 · 介质 · 厂牌 · 品番），以及一个代表版本的曲目（日本版、有条码的优先，与查询页同一排序），最后是来源链接。
// 版本走查询页同一个 /api/catalog/versions（medium=auto），曲目走 /api/release-details；只看资料，选中与否仍在右侧圆钮。
import {useEffect, useRef, useState, type ReactNode} from 'react';
import {api} from '../core/api';
import {mediumOf, MEDIUM_LABEL, MEDIA, type Medium} from '../core/medium';
import {regionName} from '../core/regions';
import type {PickedAlbum} from '../core/reservations';
import type {ReleaseCandidate, ReleaseInfo} from '../types';
import {Tracklist} from '../components/Tracklist';

const SHOWN = 4;
const DIGITAL = new Set(['deezer', 'itunes']);
const versionLine = (i: ReleaseInfo) => [i.country ? regionName(i.country) : '', i.releaseDate, i.format, i.label, i.catalogNumber]
  .filter(Boolean).join(' · ') || '资料不全的版本';
const sourceUrl = (p: PickedAlbum) => p.source === 'musicbrainz' ? `https://musicbrainz.org/release-group/${p.albumId}`
  : `https://www.discogs.com/master/${p.albumId.replace(/\D/g, '')}`;

export function ReserveAlbumDetail({pick, facts}: {pick: PickedAlbum; facts?: ReactNode}) {
  const [versions, setVersions] = useState<ReleaseCandidate[] | null>(null);
  const [tracks, setTracks] = useState<{info: ReleaseInfo; of: ReleaseInfo} | null>(null);
  const [error, setError] = useState('');
  const [attempt, setAttempt] = useState(0);
  const loaded = useRef<ReleaseCandidate[] | null>(null);   // 重试时版本已读到就只补曲目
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
        const d = await api<{releaseInfo: ReleaseInfo}>('release-details?id=' + encodeURIComponent(lead.id), undefined, opts);
        setTracks({info: d.releaseInfo, of: lead.releaseInfo});
      } catch (err) {
        if (!controller.signal.aborted) setError(err instanceof Error ? err.message : String(err));
      }
    })();
    return () => controller.abort();
  }, [pick.albumId, pick.title, pick.artist, attempt]);
  const counts = new Map<Medium, number>();
  for (const v of versions ?? []) { const m = mediumOf(v.releaseInfo.format) ?? 'other'; counts.set(m, (counts.get(m) ?? 0) + 1); }
  return <div className="reserve-detail">
    {facts ? <p className="reserve-detail-facts">{facts}</p> : null}
    {versions ? <div className="reserve-detail-sec">
      <h5>资料库里 {versions.length} 个版本{versions.length ? <small> · {MEDIA.filter(m => counts.get(m)).map(m => `${MEDIUM_LABEL[m]} ${counts.get(m)}`).join(' · ')}</small> : null}</h5>
      {versions.length ? <ul className="reserve-versions">
        {versions.slice(0, SHOWN).map(v => <li key={v.id}>{versionLine(v.releaseInfo)}</li>)}
        {versions.length > SHOWN ? <li className="is-more">还有 {versions.length - SHOWN} 个，买到后扫条码会对上具体那一版</li> : null}
      </ul> : null}
    </div> : !error ? <p className="reserve-hint" role="status">正在读取版本和曲目…</p> : null}
    {tracks ? <div className="reserve-detail-sec reserve-detail-tracks">
      <p className="reserve-detail-facts">曲目按 {versionLine(tracks.of)} 这一版</p>
      <Tracklist releaseInfo={tracks.info}/>
    </div> : null}
    {error ? <p className="reserve-hint is-error reserve-retry" role="alert"><span>{error}</span>
      <button type="button" className="reserve-text-button" onClick={() => setAttempt(n => n + 1)}>重试</button></p> : null}
    <a className="reserve-detail-link" href={sourceUrl(pick)} target="_blank" rel="noreferrer">
      在 {pick.source === 'musicbrainz' ? 'MusicBrainz' : 'Discogs'} 查看</a>
  </div>;
}
