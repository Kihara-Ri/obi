// 找专辑「按艺人找」：选中一位艺人后列出他的作品（MusicBrainz release group），按 专辑 / EP / 单曲 / 现场 / 精选 / 其他 分类，
// 默认第一个有作品的分类（通常是专辑）。每部作品是 ReserveHit：点封面放大、点文字看详情、点右侧圆钮选中 / 取消。
// 作品逐页读取（/api/catalog/artist-works，最多 MAX_PAGES 页），边读边显示，分类数字后的「+」表示还在读。
// 艺人头像用前几张专辑封面拼（ArtistAvatar）。不要求艺人在库里；封面走艺人目录同一个 /api/artists/artwork/<mbid>，失败退回 CAA 再退回首字占位。
// 查询页也用它（2026-12-08 用户：查询做成和找专辑一样）：传 list 时每个分类的作品交给调用方渲染（查询页是点开看版本），不出选中圆钮。
import {useEffect, useState, type ReactNode} from 'react';
import {api} from '../core/api';
import {CATEGORY_LABELS, CATEGORY_ORDER, artistTypeText, artistsApi, workTypeText, dedupeWorks, isAbort, statusOf,
  type ArtistWork, type CatalogCategory} from '../core/artists';
import type {PickedAlbum} from '../core/reservations';
import {pickKey} from './ReserveAlbumSearch';
import {ReserveHit} from './ReserveHit';
import {Chevron} from '../components/ui/Chevron';
import {ArtistAvatar} from '../components/ArtistAvatar/ArtistAvatar';
import {releaseDateText} from '../core/release-fields';

export interface FoundArtist {mbid: string; name: string; type: string | null; area: string | null; disambiguation: string | null}
interface WorksPage {works: ArtistWork[]; total: number; nextOffset: number | null}
const MAX_PAGES = 10;
const RETRIES = 3;          // 资料库限流（503）时每页自动再试几次，封面请求与后台预取共用同一节流
const RETRY_MS = 2500;
const wait = (ms: number, signal: AbortSignal) => new Promise<void>(done => {
  const id = window.setTimeout(done, ms); signal.addEventListener('abort', () => { window.clearTimeout(id); done(); });
});

export const artistLine = (a: FoundArtist) => [artistTypeText(a.type), a.area, a.disambiguation].filter(Boolean).join(' · ');

export function ReserveArtistWorks({artist, chosen = new Set(), onToggle = () => {}, onBack, list}: {
  artist: FoundArtist; chosen?: Set<string>; onToggle?: (a: PickedAlbum) => void; onBack?: () => void;
  list?: (works: ArtistWork[], category: CatalogCategory) => ReactNode;
}) {
  const [works, setWorks] = useState<ArtistWork[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [attempt, setAttempt] = useState(0);
  const [picked, setPicked] = useState<CatalogCategory | null>(null);
  useEffect(() => {
    const controller = new AbortController();
    setLoading(true); setError('');
    void (async () => {
      let offset: number | null = 0, all: ArtistWork[] = [];
      try {
        for (let page = 0; offset !== null && page < MAX_PAGES; page++) {
          let r: WorksPage | null = null;
          for (let tryNo = 0; !r; tryNo++) {
            try {
              r = await api<WorksPage>('catalog/artist-works', {mbid: artist.mbid, offset}, {signal: controller.signal});
            } catch (err) {
              if (tryNo >= RETRIES || statusOf(err) !== 503 || controller.signal.aborted) throw err;
              await wait(RETRY_MS, controller.signal);
            }
          }
          all = dedupeWorks([...all, ...r.works]);
          setWorks(all);
          offset = r.nextOffset;
        }
      } catch (err) {
        if (!isAbort(err) && !controller.signal.aborted) setError(err instanceof Error ? err.message : String(err));
      } finally {
        if (!controller.signal.aborted) setLoading(false);
      }
    })();
    return () => controller.abort();
  }, [artist.mbid, attempt]);
  const count = (c: CatalogCategory) => works.filter(w => w.category === c).length;
  const category = picked ?? CATEGORY_ORDER.find(c => count(c) > 0) ?? 'album';
  const shown = works.filter(w => w.category === category);
  // 头像：前 4 张专辑的封面（没有专辑就用前 4 部作品）
  const faces = (count('album') ? works.filter(w => w.category === 'album') : works).slice(0, 4).map(w => artistsApi.artworkUrl(w.mbid));
  const toPick = (w: ArtistWork): PickedAlbum => ({title: w.title, artist: artist.name, albumId: w.mbid,
    source: 'musicbrainz', year: w.firstReleaseDate?.slice(0, 4) ?? '', cover: ''});
  return <div className="reserve-artist">
    {onBack ? <button type="button" className="reserve-text-button reserve-back" onClick={onBack}><Chevron className="chev-back"/>其他结果</button> : null}
    <div className="reserve-artist-head">
      <ArtistAvatar className="reserve-artist-avatar" name={artist.name} covers={faces}/>
      <span className="reserve-item-text"><strong>{artist.name}</strong><small>{artistLine(artist) || '艺人'}</small></span>
    </div>
    <div className="reserve-cats" role="tablist" aria-label="作品分类">
      {CATEGORY_ORDER.filter(c => count(c) > 0 || c === 'album').map(c => (
        <button key={c} type="button" role="tab" aria-selected={category === c}
                className={`reserve-cat${category === c ? ' on' : ''}`} onClick={() => setPicked(c)}>
          {CATEGORY_LABELS[c]}<b>{count(c)}{loading ? '+' : ''}</b>
        </button>
      ))}
    </div>
    {error ? <p className="reserve-hint is-error reserve-retry" role="alert"><span>{works.length ? '后面的作品没读完：' : ''}{error}</span>
      <button type="button" className="reserve-text-button" onClick={() => setAttempt(n => n + 1)}>重试</button></p> : null}
    {shown.length && list ? <div className="reserve-works" key={category}>{list(shown, category)}</div>
      : shown.length ? <ul className="reserve-hits cover-zoom-group" key={category}>{shown.map(w => {
      const pick = toPick(w), art = artistsApi.artworkUrl(w.mbid);
      return <ReserveHit key={w.mbid} pick={pick} cover={art} full={art} on={chosen.has(pickKey(pick))} onToggle={onToggle}
        meta={[pick.year || '年份不详', category === 'other' ? workTypeText(w) : null].filter(Boolean).join(' · ')}
        facts={[w.firstReleaseDate ? `首发 ${releaseDateText(w.firstReleaseDate)}` : '首发日期不详', workTypeText(w)].filter(Boolean).join(' · ')}/>;
    })}</ul> : <p className="reserve-hint">{loading ? '正在读取作品…' : error ? '' : `${artist.name} 没有${CATEGORY_LABELS[category]}。`}</p>}
  </div>;
}
